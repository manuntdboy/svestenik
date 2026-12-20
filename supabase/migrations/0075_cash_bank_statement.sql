-- =====================================================================
-- Банково извлечение за месеца (21.12.2026, по предложение на счетоводител).
-- Веднъж месечно касиерът/председателят въвежда от извлечението само общите
-- суми: постъпления, плащания и наличност в края. Кайрос вади вече
-- записаното по банката за месеца (внасяния, тегления, банкови приходи и
-- разходи) и записва остатъка като „Други постъпления“ / „Други плащания“
-- (банковите такси са в плащанията). Нищо не се брои два пъти.
--  * Само за завършил месец, не преди месеца на началното салдо по банката.
--  * В месеца на началното салдо се въвежда само наличността в края –
--    Кайрос записва разликата (движенията преди Кайрос не се броят двойно).
--  * Веднъж за месец; грешно извлечение се сторнира цялото и се въвежда наново.
--  * Наличността в края трябва да съвпадне, иначе нищо не се записва.
-- =====================================================================

create table public.cash_bank_statements (
  id              uuid primary key default gen_random_uuid(),
  church_id       uuid not null references public.churches (id) on delete cascade,
  month           date not null check (extract(day from month) = 1),
  opening_month   boolean not null default false,
  total_in        numeric(16, 2),
  total_out       numeric(16, 2),
  end_balance     numeric(16, 2) not null,
  in_entry        uuid references public.cash_entries (id) on delete set null,
  out_entry       uuid references public.cash_entries (id) on delete set null,
  created_by      uuid references auth.users (id) on delete set null default auth.uid(),
  created_at      timestamptz not null default now(),
  reversed_at     timestamptz,
  reversed_by     uuid references auth.users (id) on delete set null,
  reverse_reason  text check (char_length(reverse_reason) <= 300)
);
create unique index cash_bank_statements_active on public.cash_bank_statements (church_id, month)
  where reversed_at is null;
alter table public.cash_bank_statements enable row level security;
create policy cash_bank_statements_select on public.cash_bank_statements for select to authenticated
  using (public.has_permission(church_id, 'cash'));
revoke insert, update, delete on public.cash_bank_statements from anon, authenticated;

-- Наличност по банката към дата (само одобрени записи). Сторнираната двойка
-- (запис + сторното му) не се брои – тя е нула към датата на записа, а
-- сторното често е с по-късна дата и иначе би изкривило месеца.
create or replace function public.cash_bank_balance(p_church uuid, p_to date)
returns numeric language sql stable security definer set search_path = public, extensions as $$
  select coalesce(sum(case
           when book in ('income', 'opening') and account = 'bank' then amount
           when book = 'expense' and account = 'bank' then -amount
           when book = 'transfer' and direction = 'to_bank' then amount
           when book = 'transfer' and direction = 'from_bank' then -amount
           else 0 end), 0)
    from cash_entries
   where church_id = p_church and status = 'approved' and entry_date <= p_to
     and reverses is null and reversed_by is null;
$$;
revoke execute on function public.cash_bank_balance(uuid, date) from public, anon, authenticated;

create or replace function public.cash_bank_statement(
  p_church uuid, p_month date, p_in numeric, p_out numeric, p_end numeric)
returns public.cash_bank_statements language plpgsql security definer set search_path = public, extensions as $$
declare
  m date := date_trunc('month', p_month)::date;
  m_end date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
  bank boolean := coalesce((select has_bank from cash_settings where church_id = p_church), false);
  op date;
  is_op boolean;
  rec_in numeric;
  rec_out numeric;
  bal numeric;
  other_in numeric := 0;
  other_out numeric := 0;
  label text := to_char(m, 'MM.YYYY');
  ei uuid;
  eo uuid;
  r cash_bank_statements;
begin
  if not public.cash_holder(p_church) then raise exception 'not_cash_holder'; end if;
  if not bank then raise exception 'no_bank'; end if;
  if p_month is null or p_end is null then raise exception 'bad_amount'; end if;
  perform pg_advisory_xact_lock(hashtext('bank_statement:' || p_church::text));
  if m >= date_trunc('month', current_date)::date then raise exception 'stmt_month_open'; end if;
  select min(date_trunc('month', entry_date))::date into op
    from cash_entries
   where church_id = p_church and book = 'opening' and account = 'bank' and status = 'approved'
     and reverses is null and reversed_by is null;
  if op is null then raise exception 'stmt_no_opening'; end if;
  if m < op then raise exception 'stmt_before_opening'; end if;
  if exists (select 1 from cash_bank_statements where church_id = p_church and month = m and reversed_at is null) then
    raise exception 'stmt_exists';
  end if;
  -- Чакащи записи по банката до края на месеца (и чакащи сторна на такива) –
  -- първо да се решат, иначе сметката излиза грешна.
  if exists (select 1 from cash_entries x
              where x.church_id = p_church and x.status = 'pending'
                and (x.account = 'bank' or x.book = 'transfer')
                and (x.entry_date <= m_end
                     or exists (select 1 from cash_entries o where o.id = x.reverses and o.entry_date <= m_end))) then
    raise exception 'stmt_pending';
  end if;

  is_op := (m = op);
  bal := public.cash_bank_balance(p_church, m_end);
  if is_op then
    -- Месецът на началното салдо: само наличността в края → разликата.
    if p_end > bal then other_in := p_end - bal; elsif p_end < bal then other_out := bal - p_end; end if;
  else
    if p_in is null or p_out is null or p_in < 0 or p_out < 0 then raise exception 'bad_amount'; end if;
    select coalesce(sum(amount) filter (where (book = 'income' and account = 'bank')
                                           or (book = 'transfer' and direction = 'to_bank')), 0),
           coalesce(sum(amount) filter (where (book = 'expense' and account = 'bank')
                                           or (book = 'transfer' and direction = 'from_bank')), 0)
      into rec_in, rec_out
      from cash_entries
     where church_id = p_church and status = 'approved' and entry_date between m and m_end
       and reverses is null and reversed_by is null;
    other_in := round(p_in - rec_in, 2);
    other_out := round(p_out - rec_out, 2);
    if other_in < 0 then raise exception 'stmt_in_low'; end if;
    if other_out < 0 then raise exception 'stmt_out_low'; end if;
    if round(bal + other_in - other_out, 2) <> round(p_end, 2) then raise exception 'stmt_end_mismatch'; end if;
  end if;

  if other_in > 0 then
    select id into ei from public.cash_add(p_church, 'income', other_in, 'Други постъпления', null,
      'Банково извлечение · ' || label, 'bank', null, null, m_end);
  end if;
  if other_out > 0 then
    select id into eo from public.cash_add(p_church, 'expense', other_out, 'Други плащания', null,
      'Банково извлечение · ' || label, 'bank', null, null, m_end);
  end if;
  insert into cash_bank_statements (church_id, month, opening_month, total_in, total_out, end_balance, in_entry, out_entry)
  values (p_church, m, is_op, case when is_op then null else round(p_in, 2) end,
          case when is_op then null else round(p_out, 2) end, round(p_end, 2), ei, eo)
  returning * into r;
  return r;
end;
$$;

-- Обикновеното сторно: както в 0074 + запис от извлечение не се сторнира поотделно.
create or replace function public.cash_reverse(p_entry uuid, p_reason text)
returns public.cash_entries language plpgsql security definer set search_path = public, extensions as $$
declare
  o cash_entries;
  r cash_entries;
begin
  select * into o from cash_entries where id = p_entry for update;
  if not found then raise exception 'not_found'; end if;
  if not public.cash_holder(o.church_id) then raise exception 'not_cash_holder'; end if;
  if o.status <> 'approved' or o.reverses is not null then raise exception 'not_reversible'; end if;
  if o.reversed_by is not null or exists (select 1 from cash_entries where reverses = o.id and status = 'pending') then
    raise exception 'already_reversed';
  end if;
  if nullif(trim(p_reason), '') is null then raise exception 'reason_required'; end if;
  -- Запис от банково извлечение се сторнира само заедно с цялото извлечение.
  if coalesce(current_setting('kairos.stmt_reverse', true), '') <> '1' and exists (
       select 1 from cash_bank_statements
        where reversed_at is null and (in_entry = o.id or out_entry = o.id)) then
    raise exception 'stmt_entry';
  end if;
  insert into cash_entries (church_id, book, amount, account, direction, category, category_other, note,
                            entry_date, event_id, created_by, reverses)
  values (o.church_id, o.book, -o.amount, o.account, o.direction, o.category, o.category_other,
          'Сторно на ' || case o.book when 'income' then 'П-' when 'expense' then 'Р-' when 'opening' then 'Н-' else 'Б-' end || o.number
            || ': ' || trim(p_reason),
          current_date, o.event_id, auth.uid(), o.id)
  returning * into r;
  if public.cash_approvals_off(o.church_id) then
    r := cash_book_in(r.id, 'off');
  elsif public.cash_cashier(o.church_id) is null then
    r := cash_book_in(r.id, 'single');
  end if;
  return r;
end;
$$;

-- Сторно на цялото извлечение: двата му записа се сторнират, месецът се освобождава.
create or replace function public.cash_bank_statement_reverse(p_id uuid, p_reason text)
returns public.cash_bank_statements language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_bank_statements;
  e cash_entries;
  x uuid;
begin
  select * into r from cash_bank_statements where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if not public.cash_holder(r.church_id) then raise exception 'not_cash_holder'; end if;
  if r.reversed_at is not null then raise exception 'already_reversed'; end if;
  if nullif(trim(p_reason), '') is null then raise exception 'reason_required'; end if;
  perform set_config('kairos.stmt_reverse', '1', true);
  foreach x in array array[r.in_entry, r.out_entry] loop
    continue when x is null;
    select * into e from cash_entries where id = x;
    continue when not found or e.status = 'returned' or e.reversed_by is not null;
    if e.status = 'pending' then raise exception 'stmt_entries_pending'; end if;
    perform public.cash_reverse(x, 'извлечение ' || to_char(r.month, 'MM.YYYY') || ' – ' || trim(p_reason));
  end loop;
  perform set_config('kairos.stmt_reverse', '', true);
  update cash_bank_statements
     set reversed_at = now(), reversed_by = auth.uid(), reverse_reason = trim(p_reason)
   where id = p_id
  returning * into r;
  return r;
end;
$$;

revoke execute on function public.cash_bank_statement(uuid, date, numeric, numeric, numeric) from public, anon;
revoke execute on function public.cash_bank_statement_reverse(uuid, text) from public, anon;
grant execute on function public.cash_bank_statement(uuid, date, numeric, numeric, numeric) to authenticated;
grant execute on function public.cash_bank_statement_reverse(uuid, text) to authenticated;
grant select on public.cash_bank_statements to authenticated;

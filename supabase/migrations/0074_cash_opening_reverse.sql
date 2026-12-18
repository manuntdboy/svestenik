-- =====================================================================
-- Началното салдо може да се сторнира (18.12.2026): грешно въведено салдо
-- се поправя със сторно (със задължителна причина), после се въвежда ново.
-- Старото не се трие – в книгата остават салдото, сторното му и новото.
-- Само cash_add и cash_reverse се променят; останалото е както в 0024.
-- =====================================================================

create or replace function public.cash_add(
  p_church uuid, p_book text, p_amount numeric, p_category text, p_category_other text,
  p_note text, p_account text, p_direction text, p_event uuid, p_date date)
returns public.cash_entries language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_entries;
  holder boolean := public.cash_holder(p_church);
  bank boolean := coalesce((select has_bank from cash_settings where church_id = p_church), false);
  d date := coalesce(p_date, current_date);
  closed boolean;
  auto text;
begin
  if not is_member(p_church) then raise exception 'not_member'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'bad_amount'; end if;
  if p_book not in ('income', 'expense', 'transfer', 'opening') then raise exception 'bad_book'; end if;
  if p_book <> 'income' and not holder then raise exception 'not_cash_holder'; end if;
  if p_book = 'opening' and exists (
       select 1 from cash_entries
        where church_id = p_church and book = 'opening' and account = coalesce(p_account, 'cash')
          and status <> 'returned' and reverses is null and reversed_by is null) then
    raise exception 'opening_exists';
  end if;
  if (p_book = 'transfer' or coalesce(p_account, 'cash') = 'bank') and not bank then raise exception 'no_bank'; end if;
  if d > current_date + 1 then raise exception 'future_date'; end if;
  if p_event is not null and not exists (select 1 from events where id = p_event and church_id = p_church) then
    raise exception 'not_found';
  end if;
  closed := public.cash_month_closed(p_church, d);
  insert into cash_entries (church_id, book, amount, account, direction, category, category_other, note,
                            entry_date, event_id, created_by, backdated)
  values (p_church, p_book, round(p_amount, 2),
          case when p_book = 'transfer' then 'cash' else coalesce(p_account, 'cash') end,
          case when p_book = 'transfer' then coalesce(p_direction, 'to_bank') end,
          coalesce(nullif(trim(p_category), ''), 'Друго'), nullif(trim(p_category_other), ''),
          nullif(trim(p_note), ''), d, p_event, auth.uid(), closed)
  returning * into r;
  if public.cash_approvals_off(p_church) then
    -- Тестов режим: без второ одобрение.
    r := cash_book_in(r.id, 'off');
  elsif closed then
    -- Задна дата: винаги второ одобрение; без касиер – влиза, отбелязано.
    if public.cash_cashier(p_church) is null and holder then r := cash_book_in(r.id, 'single'); end if;
  elsif p_book = 'income' then
    if holder then r := cash_book_in(r.id, 'holder'); end if;
  else
    auto := cash_auto_reason(p_church, p_book, p_amount);
    if auto is not null then r := cash_book_in(r.id, auto); end if;
  end if;
  return r;
end;
$$;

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

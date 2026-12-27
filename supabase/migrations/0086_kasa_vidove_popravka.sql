-- =====================================================================
-- Каса: свои видове приход/разход и поправка на сгрешен запис в същия ден.
-- Склад: „Дубликати на кръщелни свидетелства“.
-- =====================================================================

-- ---------- Свои видове -------------------------------------------------
create table public.cash_categories (
  id         uuid primary key default gen_random_uuid(),
  church_id  uuid not null references public.churches (id) on delete cascade,
  book       text not null check (book in ('income', 'expense')),
  name       text not null check (char_length(trim(name)) between 1 and 60),
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create unique index cash_categories_uniq on public.cash_categories (church_id, book, lower(trim(name)));
alter table public.cash_categories enable row level security;
-- Вижда ги всеки в храма (свещеникът също предава приходи); пишат се само през функциите.
create policy cash_categories_select on public.cash_categories for select to authenticated
  using (public.is_member(church_id));

create or replace function public.cash_category_add(p_church uuid, p_book text, p_name text)
returns public.cash_categories language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_categories;
  n text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if not public.cash_holder(p_church) then raise exception 'not_cash_holder'; end if;
  if p_book not in ('income', 'expense') then raise exception 'bad_book'; end if;
  if char_length(n) < 1 or char_length(n) > 60 then raise exception 'bad_name'; end if;
  if (select count(*) from cash_categories where church_id = p_church) >= 60 then raise exception 'too_many'; end if;
  select * into r from cash_categories
   where church_id = p_church and book = p_book and lower(trim(name)) = lower(n);
  if found then return r; end if;
  insert into cash_categories (church_id, book, name) values (p_church, p_book, n) returning * into r;
  return r;
end;
$$;

-- Махането не променя старите записи – те си пазят вида.
create or replace function public.cash_category_delete(p_id uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  c uuid;
begin
  select church_id into c from cash_categories where id = p_id;
  if not found then raise exception 'not_found'; end if;
  if not public.cash_holder(c) then raise exception 'not_cash_holder'; end if;
  delete from cash_categories where id = p_id;
end;
$$;
revoke execute on function public.cash_category_add(uuid, text, text) from public, anon;
revoke execute on function public.cash_category_delete(uuid) from public, anon;
grant execute on function public.cash_category_add(uuid, text, text) to authenticated;
grant execute on function public.cash_category_delete(uuid) to authenticated;

-- ---------- Поправка в същия ден ---------------------------------------
-- Следа: всяка поправка и всяко изтриване, със старите и новите стойности.
create table public.cash_entry_changes (
  id         uuid primary key default gen_random_uuid(),
  church_id  uuid not null references public.churches (id) on delete cascade,
  entry_id   uuid not null,  -- без връзка: изтритият запис го няма
  book       text not null,
  number     integer,
  action     text not null check (action in ('edit', 'delete')),
  old        jsonb not null,
  new        jsonb,
  reason     text check (char_length(reason) <= 300),
  changed_by uuid references auth.users (id) on delete set null default auth.uid(),
  changed_at timestamptz not null default now()
);
create index cash_entry_changes_church_idx on public.cash_entry_changes (church_id, changed_at);
alter table public.cash_entry_changes enable row level security;
create policy cash_entry_changes_select on public.cash_entry_changes for select to authenticated
  using (public.cash_holder(church_id));

-- Може ли записът да се поправи? null = да, иначе код на причината.
-- Само: който го е въвел и води касата; въведен днес; приход или разход;
-- без сторно; не от банково извлечение; месецът не е приключен;
-- никой друг не го е одобрил (влязъл е сам или още чака).
create or replace function public.cash_correct_block(e public.cash_entries)
returns text language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if e.created_by is distinct from auth.uid() or not public.cash_holder(e.church_id) then return 'not_owner'; end if;
  if (e.created_at at time zone 'Europe/Sofia')::date <> (now() at time zone 'Europe/Sofia')::date then
    return 'not_today';
  end if;
  if e.book not in ('income', 'expense') then return 'bad_book'; end if;
  if e.reverses is not null or e.reversed_by is not null
     or exists (select 1 from cash_entries where reverses = e.id) then
    return 'reversed';
  end if;
  if exists (select 1 from cash_bank_statements where in_entry = e.id or out_entry = e.id) then return 'stmt_entry'; end if;
  if public.cash_month_closed(e.church_id, e.entry_date) then return 'month_closed'; end if;
  if e.status = 'returned' then return 'returned'; end if;
  if e.status = 'approved' and coalesce(e.auto_reason, '') not in ('holder', 'single', 'off') then
    return 'approved_by_other';
  end if;
  return null;
end;
$$;
revoke execute on function public.cash_correct_block(public.cash_entries) from public, anon, authenticated;

create or replace function public.cash_correct(
  p_entry uuid, p_amount numeric, p_category text, p_category_other text, p_note text, p_reason text)
returns public.cash_entries language plpgsql security definer set search_path = public, extensions as $$
declare
  o cash_entries;
  r cash_entries;
  why text;
begin
  select * into o from cash_entries where id = p_entry for update;
  if not found then raise exception 'not_found'; end if;
  why := public.cash_correct_block(o);
  if why is not null then raise exception '%', why; end if;
  if p_amount is null or p_amount <= 0 or p_amount > 10000000 then raise exception 'bad_amount'; end if;
  update cash_entries
     set amount = round(p_amount, 2),
         category = coalesce(nullif(trim(p_category), ''), 'Друго'),
         category_other = nullif(trim(p_category_other), ''),
         note = nullif(trim(p_note), ''),
         donor = case when coalesce(nullif(trim(p_category), ''), 'Друго') = 'Дарение' then donor end
   where id = p_entry
  returning * into r;
  if (o.amount, o.category, coalesce(o.category_other, ''), coalesce(o.note, ''))
     is distinct from (r.amount, r.category, coalesce(r.category_other, ''), coalesce(r.note, '')) then
    insert into cash_entry_changes (church_id, entry_id, book, number, action, old, new, reason)
    values (o.church_id, o.id, o.book, o.number, 'edit',
            jsonb_build_object('amount', o.amount, 'category', o.category, 'category_other', o.category_other, 'note', o.note),
            jsonb_build_object('amount', r.amount, 'category', r.category, 'category_other', r.category_other, 'note', r.note),
            nullif(trim(p_reason), ''));
  end if;
  return r;
end;
$$;

-- Изтриване: само последният номер в книгата (номерата остават поред)
-- или запис, който още чака одобрение (той няма номер).
create or replace function public.cash_delete(p_entry uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  o cash_entries;
  why text;
begin
  select * into o from cash_entries where id = p_entry for update;
  if not found then raise exception 'not_found'; end if;
  perform 1 from churches where id = o.church_id for update;  -- заедно с номерирането
  why := public.cash_correct_block(o);
  if why is not null then raise exception '%', why; end if;
  if o.number is not null and o.number <> (select max(number) from cash_entries
                                             where church_id = o.church_id and book = o.book) then
    raise exception 'not_last';
  end if;
  insert into cash_entry_changes (church_id, entry_id, book, number, action, old, reason)
  values (o.church_id, o.id, o.book, o.number, 'delete',
          jsonb_build_object('amount', o.amount, 'category', o.category, 'category_other', o.category_other,
                             'note', o.note, 'entry_date', o.entry_date, 'account', o.account),
          nullif(trim(p_reason), ''));
  delete from cash_entries where id = p_entry;
end;
$$;
revoke execute on function public.cash_correct(uuid, numeric, text, text, text, text) from public, anon;
revoke execute on function public.cash_delete(uuid, text) from public, anon;
grant execute on function public.cash_correct(uuid, numeric, text, text, text, text) to authenticated;
grant execute on function public.cash_delete(uuid, text) to authenticated;

-- ---------- Склад: дубликати -------------------------------------------
create or replace function public.stock_item_ok(p_item text)
returns boolean language sql immutable as $$
  select p_item in ('candle_020', 'candle_050', 'candle_1', 'candle_2', 'candle_4',
                    'cert_baptism', 'cert_baptism_dup', 'cert_wedding', 'diploma');
$$;

create or replace function public.stock_item_bg(code text)
returns text language sql immutable set search_path = public as $$
  select case code
    when 'candle_020' then 'Свещи 0,20 €'
    when 'candle_050' then 'Свещи 0,50 €'
    when 'candle_1' then 'Свещи 1 €'
    when 'candle_2' then 'Свещи 2 €'
    when 'candle_4' then 'Свещи 4 €'
    when 'cert_baptism' then 'Кръщелни свидетелства'
    when 'cert_baptism_dup' then 'Дубликати на кръщелни свидетелства'
    when 'cert_wedding' then 'Венчални свидетелства'
    when 'diploma' then 'Грамоти'
    else code end;
$$;

-- ---------- Кой е предал прихода (пангарът) -----------------------------
-- За дневната справка „по хора“. Пише се името – профил не е нужен.
alter table public.cash_entries add column handed_by text check (char_length(handed_by) <= 80);

create or replace function public.cash_set_handed(p_entry uuid, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_entries;
begin
  select * into r from cash_entries where id = p_entry;
  if not found then raise exception 'not_found'; end if;
  if not public.cash_holder(r.church_id) then raise exception 'not_cash_holder'; end if;
  if r.book <> 'income' then raise exception 'bad_book'; end if;
  update cash_entries set handed_by = nullif(left(regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g'), 80), '')
   where id = p_entry;
end;
$$;
revoke execute on function public.cash_set_handed(uuid, text) from public, anon;
grant execute on function public.cash_set_handed(uuid, text) to authenticated;

-- Запазените имена за „Предал“ – падащо меню, без да се пише всеки път.
create table public.cash_handers (
  id         uuid primary key default gen_random_uuid(),
  church_id  uuid not null references public.churches (id) on delete cascade,
  name       text not null check (char_length(trim(name)) between 1 and 80),
  created_at timestamptz not null default now()
);
create unique index cash_handers_uniq on public.cash_handers (church_id, lower(trim(name)));
alter table public.cash_handers enable row level security;
create policy cash_handers_select on public.cash_handers for select to authenticated
  using (public.cash_holder(church_id));

create or replace function public.cash_hander_add(p_church uuid, p_name text)
returns public.cash_handers language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_handers;
  n text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
begin
  if not public.cash_holder(p_church) then raise exception 'not_cash_holder'; end if;
  if char_length(n) < 1 or char_length(n) > 80 then raise exception 'bad_name'; end if;
  if (select count(*) from cash_handers where church_id = p_church) >= 40 then raise exception 'too_many'; end if;
  select * into r from cash_handers where church_id = p_church and lower(trim(name)) = lower(n);
  if found then return r; end if;
  insert into cash_handers (church_id, name) values (p_church, n) returning * into r;
  return r;
end;
$$;

create or replace function public.cash_hander_delete(p_id uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  c uuid;
begin
  select church_id into c from cash_handers where id = p_id;
  if not found then raise exception 'not_found'; end if;
  if not public.cash_holder(c) then raise exception 'not_cash_holder'; end if;
  delete from cash_handers where id = p_id;
end;
$$;
revoke execute on function public.cash_hander_add(uuid, text) from public, anon;
revoke execute on function public.cash_hander_delete(uuid) from public, anon;
grant execute on function public.cash_hander_add(uuid, text) to authenticated;
grant execute on function public.cash_hander_delete(uuid) to authenticated;

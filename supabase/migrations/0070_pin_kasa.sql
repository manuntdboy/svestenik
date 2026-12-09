-- ПИН за касата и склада (председател и касиер). Пази се само като хеш;
-- 5 грешни опита – заключване за 15 минути; забравен ПИН се сменя само
-- веднага след вход с паролата (свеж ключ – до 5 минути).

create table public.cash_pins (
  user_id      uuid primary key references auth.users (id) on delete cascade,
  pin_hash     text not null,
  failed       int not null default 0,
  locked_until timestamptz,
  updated_at   timestamptz not null default now()
);
alter table public.cash_pins enable row level security;
revoke all on public.cash_pins from anon, authenticated;

create or replace function public.cash_pin_status()
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select jsonb_build_object(
    'set', exists (select 1 from cash_pins where user_id = auth.uid()),
    'locked_until', (select locked_until from cash_pins where user_id = auth.uid() and locked_until > now()));
$$;

-- Нов ПИН: първи път – направо; смяна – със стария ПИН.
create or replace function public.cash_pin_set(p_old text, p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_pins;
begin
  if auth.uid() is null then raise exception 'forbidden'; end if;
  if coalesce(p_new, '') !~ '^[0-9]{4,6}$' then raise exception 'bad_pin'; end if;
  select * into r from cash_pins where user_id = auth.uid();
  if found then
    if r.locked_until > now() then raise exception 'pin_locked'; end if;
    if coalesce(p_old, '') = '' or crypt(p_old, r.pin_hash) <> r.pin_hash then
      update cash_pins set failed = failed + 1,
             locked_until = case when failed + 1 >= 5 then now() + interval '15 minutes' end
       where user_id = auth.uid();
      raise exception 'wrong_pin';
    end if;
  end if;
  insert into cash_pins (user_id, pin_hash) values (auth.uid(), crypt(p_new, gen_salt('bf')))
  on conflict (user_id) do update set pin_hash = excluded.pin_hash, failed = 0, locked_until = null, updated_at = now();
end;
$$;

-- Проверка при отключване.
create or replace function public.cash_pin_check(p_pin text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare
  r cash_pins;
begin
  select * into r from cash_pins where user_id = auth.uid();
  if not found then return true; end if;
  if r.locked_until > now() then raise exception 'pin_locked'; end if;
  if crypt(coalesce(p_pin, ''), r.pin_hash) = r.pin_hash then
    update cash_pins set failed = 0, locked_until = null where user_id = auth.uid();
    return true;
  end if;
  update cash_pins set failed = failed + 1,
         locked_until = case when failed + 1 >= 5 then now() + interval '15 minutes' end
   where user_id = auth.uid();
  return false;
end;
$$;

-- Забравен ПИН: нов, но само до 5 минути след вход с паролата.
create or replace function public.cash_pin_reset(p_new text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  iat bigint := nullif(auth.jwt() ->> 'iat', '')::bigint;
begin
  if auth.uid() is null then raise exception 'forbidden'; end if;
  if iat is null or extract(epoch from now()) - iat > 300 then raise exception 'reauth_needed'; end if;
  if coalesce(p_new, '') !~ '^[0-9]{4,6}$' then raise exception 'bad_pin'; end if;
  insert into cash_pins (user_id, pin_hash) values (auth.uid(), crypt(p_new, gen_salt('bf')))
  on conflict (user_id) do update set pin_hash = excluded.pin_hash, failed = 0, locked_until = null, updated_at = now();
end;
$$;

revoke execute on function public.cash_pin_status() from public, anon;
revoke execute on function public.cash_pin_set(text, text) from public, anon;
revoke execute on function public.cash_pin_check(text) from public, anon;
revoke execute on function public.cash_pin_reset(text) from public, anon;
grant execute on function public.cash_pin_status() to authenticated;
grant execute on function public.cash_pin_set(text, text) to authenticated;
grant execute on function public.cash_pin_check(text) to authenticated;
grant execute on function public.cash_pin_reset(text) to authenticated;

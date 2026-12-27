-- =====================================================================
-- Роля „Канцелария“ – общ профил на канцеларията на храма.
--  * вижда календара и записва служби за всеки свещеник;
--  * не е свещеник: не е в дежурствата, не му се възлагат служби,
--    не заявява почивки, не потвърждава архиерейски служби;
--  * касата и складът – никога (дори председателят да иска).
-- =====================================================================

alter table public.church_members drop constraint if exists church_members_role_check;
alter table public.church_members add constraint church_members_role_check
  check (role in ('manager', 'priest', 'office'));

create or replace function public.is_office_user(p_church uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from church_members
                  where church_id = p_church and user_id = p_user and role = 'office');
$$;
revoke execute on function public.is_office_user(uuid, uuid) from public, anon;
grant execute on function public.is_office_user(uuid, uuid) to authenticated;

-- Председателят прави член „Канцелария“ или го връща за свещеник.
create or replace function public.set_member_office(p_church uuid, p_user uuid, p_on boolean)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  m church_members;
begin
  if not public.is_manager(p_church) then raise exception 'not_manager'; end if;
  select * into m from church_members where church_id = p_church and user_id = p_user and status = 'active';
  if not found then raise exception 'not_found'; end if;
  if m.role = 'manager' or p_user = auth.uid() then raise exception 'not_for_chair'; end if;
  if p_on then
    if exists (select 1 from duties where church_id = p_church and user_id = p_user and end_date >= current_date) then
      raise exception 'has_duties';
    end if;
    if exists (select 1 from events where church_id = p_church and assignee_id = p_user and starts_at >= now()) then
      raise exception 'has_events';
    end if;
    update church_members set role = 'office', permissions = '{}'
     where church_id = p_church and user_id = p_user;
  else
    update church_members set role = 'priest' where church_id = p_church and user_id = p_user and role = 'office';
  end if;
end;
$$;
revoke execute on function public.set_member_office(uuid, uuid, boolean) from public, anon;
grant execute on function public.set_member_office(uuid, uuid, boolean) to authenticated;

-- Канцеларията не става председател направо.
create or replace function public.trg_office_role()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  if old.role = 'office' and new.role = 'manager' then raise exception 'office_not_chair'; end if;
  if new.role = 'office' and 'cash' = any (new.permissions) then raise exception 'office_no_cash'; end if;
  return new;
end;
$$;
create trigger church_members_office before update on public.church_members
  for each row execute function public.trg_office_role();

-- Службата се възлага само на свещеник.
create or replace function public.trg_events_no_office()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  if new.church_id is not null and new.assignee_id is not null
     and (tg_op = 'INSERT' or new.assignee_id is distinct from old.assignee_id)
     and public.is_office_user(new.church_id, new.assignee_id) then
    raise exception 'office_not_assignee';
  end if;
  return new;
end;
$$;
create trigger events_no_office before insert or update on public.events
  for each row execute function public.trg_events_no_office();

-- Канцеларията не дежури и не заявява почивки.
create or replace function public.trg_duties_no_office()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  if public.is_office_user(new.church_id, new.user_id) then raise exception 'office_no_duty'; end if;
  return new;
end;
$$;
create trigger duties_no_office before insert or update on public.duties
  for each row execute function public.trg_duties_no_office();

create or replace function public.trg_leaves_no_office()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  if public.is_office_user(new.church_id, new.user_id) then raise exception 'office_no_leave'; end if;
  return new;
end;
$$;
create trigger leaves_no_office before insert on public.leave_requests
  for each row execute function public.trg_leaves_no_office();

-- Касата – никога за канцеларията (и „Предай приход“).
create or replace function public.trg_cash_no_office()
returns trigger language plpgsql set search_path = public, extensions as $$
begin
  if public.is_office_user(new.church_id, auth.uid()) then raise exception 'office_no_cash'; end if;
  return new;
end;
$$;
create trigger cash_no_office before insert on public.cash_entries
  for each row execute function public.trg_cash_no_office();

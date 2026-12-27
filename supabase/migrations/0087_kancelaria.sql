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

-- План при „Канцелария“: какво става с дежурствата и службите на профила.
--  * дежурствата от днес нататък се подреждат наново само със свещениците,
--    в досегашния им ред (кой след кого), като се прескача свещеник в почивка;
--  * службите на негово име отиват при дежурния за деня, иначе при председателя.
-- Връща {duties: [{id, start, end, from, to}], events: [{id, at, kind, to}]} – само промените.
create or replace function public.office_plan(p_church uuid, p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  slots duties[];
  r uuid[] := '{}';
  d duties;
  prev uuid;
  k integer := 0;
  n integer;
  i integer;
  j integer;
  cand uuid;
  res_d jsonb := '[]'::jsonb;
  res_e jsonb := '[]'::jsonb;
  newu uuid[] := '{}';
  e events;
  who uuid;
begin
  select coalesce(array_agg(x order by x.start_date), '{}') into slots from duties x
   where x.church_id = p_church
     and (x.start_date >= current_date or (x.user_id = p_user and x.end_date >= current_date));
  -- Редът на свещениците – както се редуват в графика; иначе по реда на присъединяване.
  foreach d in array slots loop
    if d.user_id <> p_user and not d.user_id = any (r) then r := r || d.user_id; end if;
  end loop;
  if cardinality(r) = 0 then
    select coalesce(array_agg(m.user_id order by m.joined_at), '{}') into r from church_members m
     where m.church_id = p_church and m.status = 'active' and m.role <> 'office' and m.user_id <> p_user;
  end if;
  n := cardinality(r);
  if cardinality(slots) > 0 and n > 0 then
    -- Продължава след последния дежурен преди първото пренаредено дежурство.
    select x.user_id into prev from duties x
     where x.church_id = p_church and x.start_date < slots[1].start_date and x.user_id <> p_user
     order by x.start_date desc limit 1;
    if prev is not null and prev = any (r) then k := array_position(r, prev); end if;
    for i in 1 .. cardinality(slots) loop
      d := slots[i];
      cand := r[(k % n) + 1];
      -- Свещеник в почивка се прескача.
      for j in 0 .. n - 1 loop
        if not exists (select 1 from leave_requests l
                        where l.church_id = p_church and l.user_id = r[((k + j) % n) + 1] and l.status = 'approved'
                          and l.start_date <= d.end_date and l.end_date >= d.start_date) then
          cand := r[((k + j) % n) + 1];
          k := k + j;
          exit;
        end if;
      end loop;
      k := k + 1;
      newu := newu || cand;
      if cand <> d.user_id then
        res_d := res_d || jsonb_build_object('id', d.id, 'start', d.start_date, 'end', d.end_date,
                                             'from', d.user_id, 'to', cand);
      end if;
    end loop;
  end if;
  -- Службите на профила – при дежурния за деня (след пренареждането).
  for e in select * from events where church_id = p_church and assignee_id = p_user and starts_at >= now() order by starts_at loop
    who := null;
    for i in 1 .. cardinality(slots) loop
      if (e.starts_at at time zone 'Europe/Sofia')::date between slots[i].start_date and slots[i].end_date then
        who := newu[i];
      end if;
    end loop;
    if who is null then
      select x.user_id into who from duties x
       where x.church_id = p_church and x.user_id <> p_user
         and (e.starts_at at time zone 'Europe/Sofia')::date between x.start_date and x.end_date limit 1;
    end if;
    if who is null or exists (select 1 from leave_requests l
                               where l.church_id = p_church and l.user_id = who and l.status = 'approved'
                                 and (e.starts_at at time zone 'Europe/Sofia')::date between l.start_date and l.end_date) then
      select m.user_id into who from church_members m where m.church_id = p_church and m.role = 'manager' limit 1;
    end if;
    res_e := res_e || jsonb_build_object('id', e.id, 'at', e.starts_at, 'kind', e.kind, 'to', who);
  end loop;
  return jsonb_build_object('duties', res_d, 'events', res_e);
end;
$$;
revoke execute on function public.office_plan(uuid, uuid) from public, anon, authenticated;

-- Какво ще се промени (за прозореца „Потвърди“ при председателя).
create or replace function public.office_preview(p_church uuid, p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not public.is_manager(p_church) then raise exception 'not_manager'; end if;
  return public.office_plan(p_church, p_user);
end;
$$;
revoke execute on function public.office_preview(uuid, uuid) from public, anon;
grant execute on function public.office_preview(uuid, uuid) to authenticated;

drop function if exists public.set_member_office(uuid, uuid, boolean);
-- Председателят прави член „Канцелария“ (графикът и службите се пренареждат
-- сами) или го връща за свещеник. Връща {logs, events} – за известията.
create or replace function public.set_member_office(p_church uuid, p_user uuid, p_on boolean)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  m church_members;
  plan jsonb;
  x jsonb;
  logs jsonb := '[]'::jsonb;
  evs jsonb := '[]'::jsonb;
begin
  if not public.is_manager(p_church) then raise exception 'not_manager'; end if;
  select * into m from church_members where church_id = p_church and user_id = p_user and status = 'active';
  if not found then raise exception 'not_found'; end if;
  if m.role = 'manager' or p_user = auth.uid() then raise exception 'not_for_chair'; end if;
  if not p_on then
    update church_members set role = 'priest' where church_id = p_church and user_id = p_user and role = 'office';
    return jsonb_build_object('logs', logs, 'events', evs);
  end if;
  plan := public.office_plan(p_church, p_user);
  for x in select * from jsonb_array_elements(plan->'duties') loop
    update duties set user_id = (x->>'to')::uuid where id = (x->>'id')::uuid;
    update duty_swaps set status = 'cancelled'
     where (from_duty = (x->>'id')::uuid or to_duty = (x->>'id')::uuid) and status in ('peer', 'chair');
    logs := logs || duty_log_add(p_church, (x->>'from')::uuid, 'removed', (x->>'start')::date, (x->>'end')::date)
                 || duty_log_add(p_church, (x->>'to')::uuid, 'assigned', (x->>'start')::date, (x->>'end')::date);
  end loop;
  -- Дежурство, което не намери свещеник (няма други свещеници), отпада.
  delete from duties where church_id = p_church and user_id = p_user and end_date >= current_date;
  for x in select * from jsonb_array_elements(plan->'events') loop
    update events set assignee_id = (x->>'to')::uuid, visibility = 'church' where id = (x->>'id')::uuid;
    evs := evs || to_jsonb(x->>'id');
  end loop;
  update church_members set role = 'office', permissions = '{}' where church_id = p_church and user_id = p_user;
  return jsonb_build_object('logs', logs, 'events', evs);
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

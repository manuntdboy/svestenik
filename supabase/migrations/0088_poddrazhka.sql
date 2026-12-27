-- =====================================================================
-- Страница „Поддръжка“ (само за създателя): табло с числа, поддръжка на
-- профили, броячи (общи – без връзка с човек), откъде идват хората.
-- Нищо от тук не се вижда от другите потребители.
-- =====================================================================

-- ---------- Броячи (общи, без човек) ------------------------------------
create table public.app_counters (
  day date not null default current_date,
  key text not null check (key ~ '^[a-z0-9_:.-]{1,60}$'),
  n   integer not null default 0,
  primary key (day, key)
);
alter table public.app_counters enable row level security;
revoke all on public.app_counters from anon, authenticated;

-- Приложението праща няколко ключа наведнъж (отваряне, екран, глас…).
create or replace function public.bump_counters(p_keys text[])
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  k text;
begin
  if auth.uid() is null or p_keys is null then return; end if;
  foreach k in array p_keys[1:20] loop
    if k ~ '^[a-z0-9_:.-]{1,60}$' then
      insert into app_counters (day, key, n) values ((now() at time zone 'Europe/Sofia')::date, k, 1)
      on conflict (day, key) do update set n = app_counters.n + 1;
    end if;
  end loop;
end;
$$;
revoke execute on function public.bump_counters(text[]) from public, anon;
grant execute on function public.bump_counters(text[]) to authenticated;

-- Сайтът: посещения по страница, откъде (Google, Viber…), телефон/компютър.
-- Без бисквитки и без IP – само брой на ден.
create table public.site_hits (
  day    date not null,
  path   text not null,
  ref    text not null,
  device text not null,
  n      integer not null default 0,
  primary key (day, path, ref, device)
);
alter table public.site_hits enable row level security;
revoke all on public.site_hits from anon, authenticated;

-- Колко пъти е отворена връзката „Препоръчай Кайрос“ на всеки човек.
create table public.referral_clicks (
  day      date not null,
  referrer uuid not null references auth.users (id) on delete cascade,
  n        integer not null default 0,
  primary key (day, referrer)
);
alter table public.referral_clicks enable row level security;
revoke all on public.referral_clicks from anon, authenticated;

create or replace function public.site_hit(p_path text, p_ref text, p_device text, p_r uuid default null)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  d date := (now() at time zone 'Europe/Sofia')::date;
  v_path text := left(coalesce(nullif(p_path, ''), '/'), 60);
  v_ref text := case when p_ref in ('google', 'viber', 'facebook', 'messenger', 'whatsapp', 'share', 'invite',
                                  'direct', 'other', 'bing', 'instagram', 'email')
                   or p_ref ~ '^c:[a-z0-9_-]{1,30}$' then p_ref else 'other' end;
  v_dev text := case when p_device in ('phone', 'tablet', 'computer') then p_device else 'other' end;
begin
  if v_path !~ '^/[a-z0-9/_-]*$' then return; end if;
  insert into site_hits (day, path, ref, device, n) values (d, v_path, v_ref, v_dev, 1)
  on conflict (day, path, ref, device) do update set n = site_hits.n + 1;
  if p_r is not null and exists (select 1 from profiles where id = p_r) then
    insert into referral_clicks (day, referrer, n) values (d, p_r, 1)
    on conflict (day, referrer) do update set n = referral_clicks.n + 1;
  end if;
end;
$$;
revoke execute on function public.site_hit(text, text, text, uuid) from public;
grant execute on function public.site_hit(text, text, text, uuid) to anon, authenticated;

-- ---------- Откъде е дошъл човекът ------------------------------------
-- invite (покана от храма), share (препоръка – и от кого), google, viber…,
-- c:<код> (кампания). Пише се веднъж – при първия вход след регистрация.
alter table public.profiles add column signup_source text check (char_length(signup_source) <= 40);
alter table public.profiles add column referred_by uuid references auth.users (id) on delete set null;

create or replace function public.set_signup_source(p_source text, p_r uuid default null)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  src text := lower(coalesce(p_source, ''));
begin
  if auth.uid() is null then return; end if;
  if src !~ '^(invite|share|google|viber|facebook|messenger|whatsapp|bing|instagram|email|direct|other|c:[a-z0-9_-]{1,30})$' then
    src := 'other';
  end if;
  update profiles
     set signup_source = src,
         referred_by = case when p_r is not null and p_r <> auth.uid()
                             and exists (select 1 from profiles x where x.id = p_r) then p_r end
   where id = auth.uid() and signup_source is null
     and created_at > now() - interval '14 days';
end;
$$;
revoke execute on function public.set_signup_source(text, uuid) from public, anon;
grant execute on function public.set_signup_source(text, uuid) to authenticated;

-- ---------- Поддръжка: дневник и връзки за нова парола ------------------
create table public.support_log (
  id      bigint generated always as identity primary key,
  at      timestamptz not null default now(),
  by_user uuid references auth.users (id) on delete set null,
  target  uuid references auth.users (id) on delete set null,
  action  text not null,
  details text
);
alter table public.support_log enable row level security;
revoke all on public.support_log from anon, authenticated;

create table public.support_tokens (
  token_hash text primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at    timestamptz
);
alter table public.support_tokens enable row level security;
revoke all on public.support_tokens from anon, authenticated;

create or replace function public.support_note(p_target uuid, p_action text, p_details text default null)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  insert into support_log (by_user, target, action, details) values (auth.uid(), p_target, left(p_action, 120), left(p_details, 500));
end;
$$;
revoke execute on function public.support_note(uuid, text, text) from public, anon;
grant execute on function public.support_note(uuid, text, text) to authenticated;

create or replace function public.support_guard()
returns void language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
end;
$$;

-- Еднократна връзка за нова парола – 24 часа. Връща самия ключ (пази се само отпечатъкът му).
create or replace function public.support_reset_token(p_user uuid)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  t text := encode(gen_random_bytes(24), 'hex');
begin
  perform support_guard();
  if not exists (select 1 from profiles where id = p_user) then raise exception 'not_found'; end if;
  update support_tokens set used_at = now() where user_id = p_user and used_at is null;  -- старите отпадат
  insert into support_tokens (token_hash, user_id, created_by, expires_at)
  values (encode(digest(t, 'sha256'), 'hex'), p_user, auth.uid(), now() + interval '24 hours');
  perform support_note(p_user, 'Връзка за нова парола');
  return t;
end;
$$;
revoke execute on function public.support_reset_token(uuid) from public, anon;
grant execute on function public.support_reset_token(uuid) to authenticated;

create or replace function public.support_find(p_q text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  q text := '%' || lower(trim(coalesce(p_q, ''))) || '%';
begin
  perform support_guard();
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('id', p.id, 'name', p.full_name, 'rank', p.rank, 'username', p.username,
             'email', u.email, 'suspended', p.suspended_at is not null,
             'churches', (select string_agg(c.name, ', ') from church_members m join churches c on c.id = m.church_id
                           where m.user_id = p.id)) x
      from profiles p left join auth.users u on u.id = p.id
     where lower(p.full_name) like q or lower(p.username) like q or lower(coalesce(u.email, '')) like q
     order by p.full_name limit 30) s), '[]'::jsonb);
end;
$$;
revoke execute on function public.support_find(text) from public, anon;
grant execute on function public.support_find(text) to authenticated;

create or replace function public.support_person(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  p profiles;
begin
  perform support_guard();
  select * into p from profiles where id = p_user;
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object(
    'id', p.id, 'name', p.full_name, 'rank', p.rank, 'username', p.username, 'created_at', p.created_at,
    'email', (select email from auth.users where id = p.id),
    'confirmed', (select email_confirmed_at is not null from auth.users where id = p.id),
    'last_sign_in', (select last_sign_in_at from auth.users where id = p.id),
    'suspended', p.suspended_at is not null,
    'source', p.signup_source,
    'referred_by', (select full_name from profiles where id = p.referred_by),
    'build', (select build from app_versions where user_id = p.id),
    'seen_at', (select seen_at from app_versions where user_id = p.id),
    'devices', coalesce((select jsonb_agg(jsonb_build_object('platform', platform, 'at', updated_at))
                           from device_tokens where user_id = p.id), '[]'::jsonb),
    'attempts', (select count(*) from login_attempts where username = p.username and at > now() - interval '15 minutes'),
    'memberships', coalesce((select jsonb_agg(jsonb_build_object('church_id', m.church_id, 'church', c.name,
                               'role', m.role, 'status', m.status, 'cashier', 'cash' = any (m.permissions))
                               order by c.name)
                               from church_members m join churches c on c.id = m.church_id where m.user_id = p.id), '[]'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'action', l.action, 'details', l.details) order by l.at desc)
                       from (select * from support_log where target = p.id order by at desc limit 30) l), '[]'::jsonb));
end;
$$;
revoke execute on function public.support_person(uuid) from public, anon;
grant execute on function public.support_person(uuid) to authenticated;

create or replace function public.support_unlock(p_user uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform support_guard();
  delete from login_attempts where username = (select username from profiles where id = p_user);
  perform support_note(p_user, 'Отключи входа');
end;
$$;

create or replace function public.support_set_username(p_user uuid, p_username text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  u text := lower(trim(coalesce(p_username, '')));
  old text;
begin
  perform support_guard();
  if u !~ '^[a-z0-9._-]{3,30}$' then raise exception 'bad_username'; end if;
  if exists (select 1 from profiles where username = u and id <> p_user) then raise exception 'username_taken'; end if;
  select username into old from profiles where id = p_user;
  if not found then raise exception 'not_found'; end if;
  update profiles set username = u where id = p_user;
  perform support_note(p_user, 'Смени потребителското име', old || ' → ' || u);
end;
$$;

-- Изход от всички устройства: известията спират веднага; сесиите – доколкото
-- базата позволява (връща дали са спрени и те).
create or replace function public.support_logout_all(p_user uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  sessions boolean := true;
begin
  perform support_guard();
  delete from device_tokens where user_id = p_user;
  begin
    execute 'delete from auth.sessions where user_id = $1' using p_user;
  exception when others then
    sessions := false;
  end;
  perform support_note(p_user, 'Изход от всички устройства');
  return jsonb_build_object('sessions', sessions);
end;
$$;

-- Преместване в друг храм и одобряване на чакаща заявка.
create or replace function public.support_move(p_user uuid, p_from uuid, p_to uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform support_guard();
  if exists (select 1 from church_members where church_id = p_from and user_id = p_user and role = 'manager') then
    raise exception 'is_chair';
  end if;
  if not exists (select 1 from churches where id = p_to) then raise exception 'not_found'; end if;
  delete from church_members where church_id = p_from and user_id = p_user;
  insert into church_members (church_id, user_id, role, status) values (p_to, p_user, 'priest', 'active')
  on conflict (church_id, user_id) do update set status = 'active';
  perform support_note(p_user, 'Премести в друг храм',
    (select name from churches where id = p_from) || ' → ' || (select name from churches where id = p_to));
end;
$$;

create or replace function public.support_approve(p_church uuid, p_user uuid)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  perform support_guard();
  update church_members set status = 'active' where church_id = p_church and user_id = p_user and status = 'pending';
  if not found then raise exception 'not_found'; end if;
  perform support_note(p_user, 'Одобри влизане в храм', (select name from churches where id = p_church));
end;
$$;
revoke execute on function public.support_unlock(uuid) from public, anon;
revoke execute on function public.support_set_username(uuid, text) from public, anon;
revoke execute on function public.support_logout_all(uuid) from public, anon;
revoke execute on function public.support_move(uuid, uuid, uuid) from public, anon;
revoke execute on function public.support_approve(uuid, uuid) from public, anon;
grant execute on function public.support_unlock(uuid) to authenticated;
grant execute on function public.support_set_username(uuid, text) to authenticated;
grant execute on function public.support_logout_all(uuid) to authenticated;
grant execute on function public.support_move(uuid, uuid, uuid) to authenticated;
grant execute on function public.support_approve(uuid, uuid) to authenticated;

-- ---------- Таблото ------------------------------------------------------
-- Всичко наведнъж; p_days – периодът за „последните N дни“.
create or replace function public.creator_dashboard(p_days integer default 30)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  d integer := greatest(1, least(coalesce(p_days, 30), 365));
  since timestamptz := now() - make_interval(days => d);
  prev timestamptz := now() - make_interval(days => 2 * d);
  res jsonb;
begin
  perform support_guard();
  create temp table if not exists _real on commit drop as select id from churches where not coalesce(is_demo, false);
  truncate _real;
  insert into _real select id from churches where not coalesce(is_demo, false);
  create temp table if not exists _people on commit drop as select user_id from church_members where false;
  truncate _people;
  insert into _people select distinct m.user_id from church_members m join _real r on r.id = m.church_id where m.status = 'active';
  create temp table if not exists _log on commit drop as select * from activity_log where false;
  truncate _log;
  insert into _log select l.* from activity_log l
   where l.at > prev and (l.church_id is null or l.church_id in (select id from _real))
     and l.actor_id is distinct from null;

  res := jsonb_build_object(
    'generated_at', now(), 'days', d,
    'kpi', jsonb_build_object(
      'churches', (select count(*) from _real),
      'people', (select count(*) from _people),
      'chairs', (select count(*) from church_members m join _real r on r.id = m.church_id where m.status = 'active' and m.role = 'manager'),
      'office', (select count(*) from church_members m join _real r on r.id = m.church_id where m.status = 'active' and m.role = 'office'),
      'dioceses', (select count(distinct c.diocese_id) from churches c join _real r on r.id = c.id),
      'events', (select count(*) from events e join _real r on r.id = e.church_id),
      'events_p', (select count(*) from events e join _real r on r.id = e.church_id where e.created_at > since),
      'events_pp', (select count(*) from events e join _real r on r.id = e.church_id where e.created_at > prev and e.created_at <= since),
      'cash', (select count(*) from cash_entries e join _real r on r.id = e.church_id),
      'cash_p', (select count(*) from cash_entries e join _real r on r.id = e.church_id where e.created_at > since),
      'stock', (select count(*) from stock_moves e join _real r on r.id = e.church_id),
      'stock_p', (select count(*) from stock_moves e join _real r on r.id = e.church_id where e.created_at > since),
      'duties', (select count(*) from duties e join _real r on r.id = e.church_id),
      'leaves', (select count(*) from leave_requests e join _real r on r.id = e.church_id),
      'chat', (select count(*) from chat_messages e join _real r on r.id = e.church_id),
      'feedback', (select count(*) from feedback),
      'surveys', (select count(*) from survey_responses),
      'actions_p', (select count(*) from _log where at > since),
      'actions_pp', (select count(*) from _log where at <= since),
      'active_p', (select count(distinct actor_id) from _log where at > since),
      'active_pp', (select count(distinct actor_id) from _log where at <= since),
      'active_7', (select count(distinct actor_id) from _log where at > now() - interval '7 days'),
      'active_1', (select count(distinct actor_id) from _log where at > now() - interval '1 day'),
      'new_people_p', (select count(*) from profiles p where p.created_at > since and p.id in (select user_id from _people)),
      'new_churches_p', (select count(*) from churches c join _real r on r.id = c.id where c.created_at > since),
      'errors_p', (select count(*) from app_errors where at > since),
      'opens_p', (select coalesce(sum(n), 0) from app_counters where key = 'open' and day > (since at time zone 'Europe/Sofia')::date),
      'min_build', (select min_build from app_config),
      'latest_build', (select max(build) from app_versions)),
    'daily', coalesce((select jsonb_agg(x order by x->>'day') from (
        select jsonb_build_object('day', g::date,
          'actions', (select count(*) from _log where (at at time zone 'Europe/Sofia')::date = g::date),
          'active', (select count(distinct actor_id) from _log where (at at time zone 'Europe/Sofia')::date = g::date),
          'opens', (select coalesce(sum(n), 0) from app_counters where key = 'open' and day = g::date),
          'new_people', (select count(*) from profiles where (created_at at time zone 'Europe/Sofia')::date = g::date),
          'errors', (select count(*) from app_errors where (at at time zone 'Europe/Sofia')::date = g::date),
          'site', (select coalesce(sum(n), 0) from site_hits where day = g::date)) x
          from generate_series((now() at time zone 'Europe/Sofia')::date - (d - 1), (now() at time zone 'Europe/Sofia')::date, interval '1 day') g) s), '[]'::jsonb),
    'heat', coalesce((select jsonb_agg(jsonb_build_object('dow', dw, 'hour', hr, 'n', n)) from (
        select extract(isodow from at at time zone 'Europe/Sofia')::int dw, extract(hour from at at time zone 'Europe/Sofia')::int hr, count(*) n
          from _log where at > since group by 1, 2) h), '[]'::jsonb),
    'actions', coalesce((select jsonb_agg(jsonb_build_object('action', action, 'n', n) order by n desc) from (
        select action, count(*) n from _log where at > since group by 1) a), '[]'::jsonb),
    'kinds', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'n', n, 'p', np) order by n desc) from (
        select e.kind, count(*) n, count(*) filter (where e.created_at > since) np
          from events e join _real r on r.id = e.church_id group by 1) k), '[]'::jsonb),
    'versions', coalesce((select jsonb_agg(jsonb_build_object('build', build, 'n', n, 'last', last) order by build desc) from (
        select build, count(*) n, max(seen_at) last from app_versions group by 1) v), '[]'::jsonb),
    'devices', coalesce((select jsonb_agg(jsonb_build_object('platform', platform, 'people', n)) from (
        select platform, count(distinct user_id) n from device_tokens group by 1) x), '[]'::jsonb),
    'counters', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'n', n) order by n desc) from (
        select key, sum(n) n from app_counters where day > (since at time zone 'Europe/Sofia')::date group by 1) c), '[]'::jsonb),
    'churches', coalesce((select jsonb_agg(x order by x->>'last' desc nulls last) from (
        select jsonb_build_object('id', c.id, 'name', c.name, 'place', c.settlement, 'created_at', c.created_at,
          'diocese', (select name from dioceses where id = c.diocese_id),
          'members', (select count(*) from church_members m where m.church_id = c.id and m.status = 'active'),
          'pending', (select count(*) from church_members m where m.church_id = c.id and m.status = 'pending'),
          'office', (select count(*) from church_members m where m.church_id = c.id and m.status = 'active' and m.role = 'office'),
          'cash_on', c.cash_enabled, 'stock_on', c.stock_enabled,
          'actions', (select count(*) from _log l where l.church_id = c.id and l.at > since),
          'events', (select count(*) from events e where e.church_id = c.id and e.created_at > since),
          'cash', (select count(*) from cash_entries e where e.church_id = c.id and e.created_at > since),
          'stock', (select count(*) from stock_moves e where e.church_id = c.id and e.created_at > since),
          'duties', (select count(*) from duties e where e.church_id = c.id and e.end_date >= current_date),
          'chat', (select count(*) from chat_messages e where e.church_id = c.id and e.created_at > since),
          'last', (select max(l.at) from activity_log l where l.church_id = c.id),
          'old_versions', (select count(*) from church_members m join app_versions v on v.user_id = m.user_id
                            where m.church_id = c.id and m.status = 'active' and v.build < (select max(build) from app_versions))) x
          from churches c join _real r on r.id = c.id) s), '[]'::jsonb),
    'people', coalesce((select jsonb_agg(x order by (x->>'actions')::int desc) from (
        select jsonb_build_object('id', p.id, 'name', p.full_name, 'rank', p.rank, 'username', p.username, 'created_at', p.created_at,
          'churches', (select string_agg(c.name, ', ') from church_members m join churches c on c.id = m.church_id
                        where m.user_id = p.id and m.status = 'active' and not coalesce(c.is_demo, false)),
          'role', (select case when bool_or(m.role = 'manager') then 'председател' when bool_or(m.role = 'office') then 'канцелария'
                               when bool_or('cash' = any (m.permissions)) then 'касиер' else 'свещеник' end
                     from church_members m where m.user_id = p.id and m.status = 'active'),
          'days', (select count(distinct (l.at at time zone 'Europe/Sofia')::date) from _log l where l.actor_id = p.id and l.at > since),
          'actions', (select count(*) from _log l where l.actor_id = p.id and l.at > since),
          'sections', (select coalesce(jsonb_agg(distinct s), '[]'::jsonb) from (
                         select case when l.action like '%каса%' or l.action like 'Одобри запис%' or l.action like 'Сторно%' then 'каса'
                                     when l.action like 'Склад%' then 'склад'
                                     when l.action like '%дежурств%' then 'дежурства'
                                     when l.action like '%почивк%' then 'почивки'
                                     when l.action like '%събитие%' or l.action like '%проведено%' then 'календар'
                                     else null end s
                           from _log l where l.actor_id = p.id and l.at > since) z where s is not null),
          'last_action', (select max(l.at) from activity_log l where l.actor_id = p.id),
          'build', (select build from app_versions where user_id = p.id),
          'seen_at', (select seen_at from app_versions where user_id = p.id),
          'devices', (select string_agg(distinct platform, ', ') from device_tokens where user_id = p.id),
          'source', p.signup_source, 'referred_by', (select full_name from profiles r where r.id = p.referred_by),
          'suspended', p.suspended_at is not null) x
          from profiles p where p.id in (select user_id from _people)) s), '[]'::jsonb),
    'sources', coalesce((select jsonb_agg(jsonb_build_object('source', coalesce(signup_source, 'неизвестно'), 'n', n) order by n desc) from (
        select signup_source, count(*) n from profiles where id in (select user_id from _people) group by 1) x), '[]'::jsonb),
    'referrers', coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'people', coalesce(r.n, 0), 'clicks', coalesce(c.n, 0))
                                order by coalesce(r.n, 0) desc, coalesce(c.n, 0) desc)
        from profiles p
        left join (select referred_by id, count(*) n from profiles where referred_by is not null group by 1) r on r.id = p.id
        left join (select referrer id, sum(n) n from referral_clicks group by 1) c on c.id = p.id
       where r.n is not null or c.n is not null), '[]'::jsonb),
    'site', jsonb_build_object(
      'paths', coalesce((select jsonb_agg(jsonb_build_object('path', path, 'n', n) order by n desc) from (
          select path, sum(n) n from site_hits where day > (since at time zone 'Europe/Sofia')::date group by 1) x), '[]'::jsonb),
      'refs', coalesce((select jsonb_agg(jsonb_build_object('ref', ref, 'n', n) order by n desc) from (
          select ref, sum(n) n from site_hits where day > (since at time zone 'Europe/Sofia')::date group by 1) x), '[]'::jsonb),
      'devices', coalesce((select jsonb_agg(jsonb_build_object('device', device, 'n', n) order by n desc) from (
          select device, sum(n) n from site_hits where day > (since at time zone 'Europe/Sofia')::date group by 1) x), '[]'::jsonb)),
    'health', jsonb_build_object(
      'errors', coalesce((select jsonb_agg(x order by (x->>'n')::int desc) from (
          select jsonb_build_object('build', build, 'screen', screen, 'message', left(split_part(message, E'\n', 1), 160),
                                    'n', count(*), 'people', count(distinct user_id), 'last', max(at)) x
            from app_errors where at > since group by build, screen, left(split_part(message, E'\n', 1), 160)
            order by count(*) desc limit 40) s), '[]'::jsonb),
      'notify', coalesce((select jsonb_agg(jsonb_build_object('type', type, 'status', status, 'n', n) order by type, status) from (
          select type, status, count(*) n from notify_log where at > since group by 1, 2) x), '[]'::jsonb),
      'blocked', (select count(*) from (select username from login_attempts where at > now() - interval '1 day'
                                          group by username having count(*) >= 5) b),
      'resets', (select count(*) from password_resets where at > since),
      'db_bytes', pg_database_size(current_database()),
      'tables', coalesce((select jsonb_agg(jsonb_build_object('table', relname, 'rows', n_live_tup, 'bytes', pg_total_relation_size(relid))
                                order by pg_total_relation_size(relid) desc)
          from (select * from pg_stat_user_tables where schemaname = 'public' order by pg_total_relation_size(relid) desc limit 15) t), '[]'::jsonb)),
    'feedback', coalesce((select jsonb_agg(x order by x->>'at' desc) from (
        select jsonb_build_object('at', f.at, 'body', f.body, 'done', f.done, 'build', f.build,
          'user', (select full_name from profiles where id = f.user_id),
          'reply_to', (select title from announcements where id = f.announcement_id)) x
          from feedback f order by f.at desc limit 50) s), '[]'::jsonb),
    'survey', jsonb_build_object(
      'n', (select count(*) from survey_responses),
      'recommend', (select round(avg(recommend)::numeric, 1) from survey_responses where recommend is not null),
      'nps', (select round(100.0 * (count(*) filter (where recommend >= 9) - count(*) filter (where recommend <= 6)) / nullif(count(recommend), 0))
                from survey_responses),
      'sources', coalesce((select jsonb_agg(jsonb_build_object('source', source, 'n', n) order by n desc) from (
          select coalesce(source, '—') source, count(*) n from survey_responses group by 1) x), '[]'::jsonb),
      'frequency', coalesce((select jsonb_agg(jsonb_build_object('frequency', frequency, 'n', n) order by n desc) from (
          select coalesce(frequency, '—') frequency, count(*) n from survey_responses group by 1) x), '[]'::jsonb),
      'ratings', coalesce((select jsonb_agg(jsonb_build_object('section', k, 'avg', a, 'n', n) order by k) from (
          select r.key k, round(avg((r.value #>> '{}')::numeric), 1) a, count(*) n
            from survey_responses s, jsonb_each(s.ratings) r
           where jsonb_typeof(r.value) = 'number' group by r.key) x), '[]'::jsonb),
      'missing', coalesce((select jsonb_agg(missing order by at desc) from survey_responses where nullif(trim(missing), '') is not null), '[]'::jsonb)),
    'announcements', coalesce((select jsonb_agg(x order by x->>'at' desc) from (
        select jsonb_build_object('at', a.created_at, 'title', a.title,
          'to', case when a.can_reply then (select full_name from profiles where id = a.recipient_id) end,
          'church', (select name from churches where id = a.church_id),
          'seen', (select count(*) - 1 from announcement_seen s where s.announcement_id = a.id),
          'replies', (select count(*) from feedback f where f.announcement_id = a.id)) x
          from announcements a where a.recipient_id is null or a.can_reply order by a.created_at desc limit 30) s), '[]'::jsonb),
    'support_log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'action', l.action, 'details', l.details,
                               'target', (select full_name from profiles where id = l.target)) order by l.at desc)
        from (select * from support_log order by at desc limit 60) l), '[]'::jsonb),
    'pending', coalesce((select jsonb_agg(jsonb_build_object('church_id', m.church_id, 'church', c.name, 'user_id', m.user_id,
                               'name', p.full_name, 'since', m.joined_at))
        from church_members m join churches c on c.id = m.church_id join profiles p on p.id = m.user_id
       where m.status = 'pending'), '[]'::jsonb),
    'all_churches', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name) from churches), '[]'::jsonb)
  );
  return res;
end;
$$;
revoke execute on function public.creator_dashboard(integer) from public, anon;
grant execute on function public.creator_dashboard(integer) to authenticated;

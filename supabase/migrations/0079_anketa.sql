-- Анкета „Помогнете ни да подобрим Кайрос“.
-- Отваря се сама веднъж: 30 дни след регистрацията, но не преди 7 януари 2027
-- (след Богоявление). Може да се попълва пак от „Обратна връзка“.
-- Анонимен отговор не пази кой го е дал (няма user_id, роля и дни в Кайрос).

create table public.survey_responses (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid references public.profiles (id) on delete set null, -- null = анонимно
  at         timestamptz not null default now(),
  ratings    jsonb not null default '{}'::jsonb,  -- {"calendar": {"stars": 5, "comment": "…"}}
  missing    text check (char_length(missing) <= 2000),
  recommend  smallint check (recommend between 0 and 10),
  frequency  text check (frequency in ('daily', 'weekly', 'rarely')),
  source     text check (source in ('colleague', 'invite', 'internet', 'other')),
  source_other text check (char_length(source_other) <= 300),
  platform   text check (platform in ('android', 'ios', 'web')),
  build      integer,
  role       text,
  days_used  integer
);
alter table public.survey_responses enable row level security; -- само през функциите долу

-- Кога е показана сама и кога е изпратена последно (за честота). Не се вижда от създателя.
create table public.survey_seen (
  user_id        uuid primary key references public.profiles (id) on delete cascade,
  shown_at       timestamptz,
  last_submit_at timestamptz
);
alter table public.survey_seen enable row level security;
revoke all on public.survey_responses, public.survey_seen from public, anon, authenticated;

create or replace function public.survey_due()
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null
     and not exists (select 1 from survey_seen s where s.user_id = auth.uid() and s.shown_at is not null)
     and now() >= greatest((timestamp '2027-01-07 00:00' at time zone 'Europe/Sofia'),
                           (select p.created_at + interval '30 days' from profiles p where p.id = auth.uid()));
$$;

create or replace function public.survey_mark_shown()
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  insert into survey_seen (user_id, shown_at) values (auth.uid(), now())
    on conflict (user_id) do update set shown_at = coalesce(survey_seen.shown_at, now());
end;
$$;

create or replace function public.survey_submit(p_anonymous boolean, p_ratings jsonb, p_missing text,
                                                p_recommend integer, p_frequency text, p_platform text, p_build integer,
                                                p_source text default null, p_source_other text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  k text;
  v jsonb;
  clean jsonb := '{}'::jsonb;
  st int;
  cm text;
  miss text := nullif(btrim(coalesce(p_missing, '')), '');
  role_txt text;
begin
  if me is null then raise exception 'not_authenticated'; end if;
  if exists (select 1 from survey_seen where user_id = me and last_submit_at > now() - interval '2 minutes') then
    raise exception 'survey_too_soon';
  end if;
  if p_ratings is not null and jsonb_typeof(p_ratings) = 'object' then
    for k, v in select * from jsonb_each(p_ratings) loop
      continue when k not in ('calendar', 'reminders', 'voice', 'duties', 'leaves', 'chat', 'cash', 'stock', 'ical');
      continue when jsonb_typeof(v) <> 'object';
      st := case when jsonb_typeof(v->'stars') = 'number' then (v->>'stars')::numeric::int end;
      cm := nullif(btrim(left(coalesce(v->>'comment', ''), 1000)), '');
      if st is not null and (st < 1 or st > 5) then st := null; end if;
      continue when st is null and cm is null;
      clean := clean || jsonb_build_object(k, jsonb_strip_nulls(jsonb_build_object('stars', st, 'comment', cm)));
    end loop;
  end if;
  if p_recommend is not null and (p_recommend < 0 or p_recommend > 10) then raise exception 'bad_amount'; end if;
  if p_frequency is not null and p_frequency not in ('daily', 'weekly', 'rarely') then raise exception 'bad_amount'; end if;
  if p_source is not null and p_source not in ('colleague', 'invite', 'internet', 'other') then raise exception 'bad_amount'; end if;
  if clean = '{}'::jsonb and miss is null and p_recommend is null and p_frequency is null and p_source is null then
    raise exception 'survey_empty';
  end if;
  if not coalesce(p_anonymous, false) then
    select case when bool_or(m.role = 'manager') then 'председател' else 'свещеник' end
           || case when bool_or('cash' = any (m.permissions)) then ' · касиер' else '' end
      into role_txt
      from church_members m where m.user_id = me;
  end if;
  insert into survey_responses (user_id, ratings, missing, recommend, frequency, source, source_other,
                                platform, build, role, days_used)
  values (case when coalesce(p_anonymous, false) then null else me end,
          clean, left(miss, 2000), p_recommend, p_frequency, p_source,
          case when p_source = 'other' then nullif(btrim(left(coalesce(p_source_other, ''), 300)), '') end,
          case when p_platform in ('android', 'ios', 'web') then p_platform end, p_build,
          case when coalesce(p_anonymous, false) then null else role_txt end,
          case when coalesce(p_anonymous, false) then null
               else (select (now()::date - p.created_at::date) from profiles p where p.id = me) end);
  insert into survey_seen (user_id, shown_at, last_submit_at) values (me, now(), now())
    on conflict (user_id) do update set shown_at = coalesce(survey_seen.shown_at, now()), last_submit_at = now();
end;
$$;

create or replace function public.creator_survey()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'at', r.at, 'user_id', r.user_id, 'name', p.full_name, 'rank', p.rank,
      'ratings', r.ratings, 'missing', r.missing, 'recommend', r.recommend, 'frequency', r.frequency, 'source', r.source, 'source_other', r.source_other,
      'platform', r.platform, 'build', r.build, 'role', r.role, 'days_used', r.days_used) order by r.at desc)
    from (select * from survey_responses order by at desc limit 1000) r
    left join profiles p on p.id = r.user_id), '[]'::jsonb);
end;
$$;

revoke all on function public.survey_due() from public, anon;
revoke all on function public.survey_mark_shown() from public, anon;
revoke all on function public.survey_submit(boolean, jsonb, text, integer, text, text, integer, text, text) from public, anon;
revoke all on function public.creator_survey() from public, anon;
grant execute on function public.survey_due() to authenticated;
grant execute on function public.survey_mark_shown() to authenticated;
grant execute on function public.survey_submit(boolean, jsonb, text, integer, text, text, integer, text, text) to authenticated;
grant execute on function public.creator_survey() to authenticated;

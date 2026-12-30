-- Анкета: „Къде ползвате Кайрос най-често?“ (телефон, настолна версия или двете)
-- и оценка на настолната версия (ключ 'desktop' в ratings, само ако не е „на телефона“).
-- Плюс малка справка за „Поддръжка“: оценките по раздели (звездите са в обект –
-- старата справка в таблото ги търсеше като число и не показваше нищо) и къде ползват.

alter table public.survey_responses
  add column device text check (device in ('phone', 'desktop', 'both'));

drop function public.survey_submit(boolean, jsonb, text, integer, text, text, integer, text, text);

create or replace function public.survey_submit(p_anonymous boolean, p_ratings jsonb, p_missing text,
                                                p_recommend integer, p_frequency text, p_platform text, p_build integer,
                                                p_source text default null, p_source_other text default null,
                                                p_device text default null)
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
      continue when k not in ('calendar', 'reminders', 'voice', 'duties', 'leaves', 'chat', 'cash', 'stock', 'ical', 'desktop');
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
  if p_device is not null and p_device not in ('phone', 'desktop', 'both') then raise exception 'bad_amount'; end if;
  if clean = '{}'::jsonb and miss is null and p_recommend is null and p_frequency is null and p_source is null and p_device is null then
    raise exception 'survey_empty';
  end if;
  if not coalesce(p_anonymous, false) then
    select case when bool_or(m.role = 'manager') then 'председател' else 'свещеник' end
           || case when bool_or('cash' = any (m.permissions)) then ' · касиер' else '' end
      into role_txt
      from church_members m where m.user_id = me;
  end if;
  insert into survey_responses (user_id, ratings, missing, recommend, frequency, source, source_other,
                                platform, build, role, days_used, device)
  values (case when coalesce(p_anonymous, false) then null else me end,
          clean, left(miss, 2000), p_recommend, p_frequency, p_source,
          case when p_source = 'other' then nullif(btrim(left(coalesce(p_source_other, ''), 300)), '') end,
          case when p_platform in ('android', 'ios', 'web') then p_platform end, p_build,
          case when coalesce(p_anonymous, false) then null else role_txt end,
          case when coalesce(p_anonymous, false) then null
               else (select (now()::date - p.created_at::date) from profiles p where p.id = me) end,
          p_device);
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
      'ratings', r.ratings, 'missing', r.missing, 'recommend', r.recommend, 'frequency', r.frequency, 'source', r.source, 'source_other', r.source_other, 'device', r.device,
      'platform', r.platform, 'build', r.build, 'role', r.role, 'days_used', r.days_used) order by r.at desc)
    from (select * from survey_responses order by at desc limit 1000) r
    left join profiles p on p.id = r.user_id), '[]'::jsonb);
end;
$$;


create or replace function public.support_survey()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'devices', coalesce((select jsonb_agg(jsonb_build_object('device', d, 'n', n) order by n desc) from (
        select coalesce(device, '—') d, count(*) n from survey_responses group by 1) x), '[]'::jsonb),
    'ratings', coalesce((select jsonb_agg(jsonb_build_object('section', k, 'avg', a, 'n', n) order by a desc) from (
        select r.key k, round(avg((r.value->>'stars')::numeric), 1) a, count(*) n
          from survey_responses s, jsonb_each(s.ratings) r
         where jsonb_typeof(r.value) = 'object' and jsonb_typeof(r.value->'stars') = 'number'
         group by r.key) x), '[]'::jsonb),
    'desktop_comments', coalesce((select jsonb_agg(c order by at desc) from (
        select at, ratings->'desktop'->>'comment' c from survey_responses
         where nullif(btrim(ratings->'desktop'->>'comment'), '') is not null order by at desc limit 50) x), '[]'::jsonb));
end;
$$;

revoke all on function public.survey_submit(boolean, jsonb, text, integer, text, text, integer, text, text, text) from public, anon;
revoke all on function public.support_survey() from public, anon;
grant execute on function public.survey_submit(boolean, jsonb, text, integer, text, text, integer, text, text, text) to authenticated;
grant execute on function public.support_survey() to authenticated;

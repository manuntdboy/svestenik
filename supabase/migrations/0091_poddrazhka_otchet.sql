-- Поддръжка: отчет за период, проверка на данните, подробности за грешка,
-- известията и последните действия на човек, поправки в касата.
-- Всичко е само за създателя (support_guard). Без суми, бележки и данни
-- за хората, за които са службите.

-- Последното известие до всяко устройство (пише го функцията notify).
alter table public.device_tokens add column if not exists last_push_at timestamptz;
alter table public.device_tokens add column if not exists last_push_ok boolean;
alter table public.device_tokens add column if not exists last_push_error text;

-- ---------------------------------------------------------------- отчет
create or replace function public.support_report(p_hours integer)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  h integer := greatest(1, least(coalesce(p_hours, 24), 24 * 366));
  t1 timestamptz := now();
  t0 timestamptz := now() - make_interval(hours => h);
  tp timestamptz := now() - make_interval(hours => 2 * h);
  real_ids uuid[];
  f jsonb;
begin
  perform support_guard();
  select coalesce(array_agg(id), '{}') into real_ids from churches where not coalesce(is_demo, false);

  select jsonb_object_agg(k, jsonb_build_object('cur', cur, 'prev', prv)) into f from (
  select 'active' k,
         (select count(distinct actor_id) from activity_log where at > t0 and (church_id is null or church_id = any (real_ids))) cur,
         (select count(distinct actor_id) from activity_log where at > tp and at <= t0 and (church_id is null or church_id = any (real_ids))) prv
  union all select 'actions',
         (select count(*) from activity_log where at > t0 and actor_id is not null and (church_id is null or church_id = any (real_ids))),
         (select count(*) from activity_log where at > tp and at <= t0 and actor_id is not null and (church_id is null or church_id = any (real_ids)))
  union all select 'events',
         (select count(*) from events where created_at > t0 and church_id = any (real_ids)),
         (select count(*) from events where created_at > tp and created_at <= t0 and church_id = any (real_ids))
  union all select 'people',
         (select count(*) from profiles where created_at > t0),
         (select count(*) from profiles where created_at > tp and created_at <= t0)
  union all select 'churches',
         (select count(*) from churches where created_at > t0 and not coalesce(is_demo, false)),
         (select count(*) from churches where created_at > tp and created_at <= t0 and not coalesce(is_demo, false))
  union all select 'cash',
         (select count(*) from cash_entries where created_at > t0 and church_id = any (real_ids)),
         (select count(*) from cash_entries where created_at > tp and created_at <= t0 and church_id = any (real_ids))
  union all select 'stock',
         (select count(*) from stock_moves where created_at > t0 and church_id = any (real_ids)),
         (select count(*) from stock_moves where created_at > tp and created_at <= t0 and church_id = any (real_ids))
  union all select 'chat',
         (select count(*) from chat_messages where created_at > t0 and church_id = any (real_ids)),
         (select count(*) from chat_messages where created_at > tp and created_at <= t0 and church_id = any (real_ids))
  union all select 'errors',
         (select count(*) from app_errors where at > t0),
         (select count(*) from app_errors where at > tp and at <= t0)
  union all select 'feedback',
         (select count(*) from feedback where at > t0),
         (select count(*) from feedback where at > tp and at <= t0)
  union all select 'site',
         (select coalesce(sum(n), 0) from site_hits where day >= (t0 at time zone 'Europe/Sofia')::date),
         (select coalesce(sum(n), 0) from site_hits where day >= (tp at time zone 'Europe/Sofia')::date
                                                         and day < (t0 at time zone 'Europe/Sofia')::date)
  union all select 'notify_bad',
         (select count(*) from notify_log where at > t0 and status >= 300),
         (select count(*) from notify_log where at > tp and at <= t0 and status >= 300)) v(k, cur, prv);
  return jsonb_build_object(
    'hours', h, 'from', t0, 'to', t1, 'figures', f,
    -- колко назад се пазят данните: действия 180 дни, грешки 60 дни
    'activity_since', (select min(at) from activity_log),
    'errors_since', (select min(at) from app_errors),
    'top_actions', coalesce((select jsonb_agg(jsonb_build_object('action', action, 'n', n) order by n desc) from (
        select action, count(*) n from activity_log
         where at > t0 and actor_id is not null and (church_id is null or church_id = any (real_ids))
         group by action order by count(*) desc limit 8) x), '[]'::jsonb),
    'top_churches', coalesce((select jsonb_agg(jsonb_build_object('church', c.name, 'n', x.n) order by x.n desc) from (
        select church_id, count(*) n from activity_log
         where at > t0 and church_id = any (real_ids) group by church_id order by count(*) desc limit 8) x
        join churches c on c.id = x.church_id), '[]'::jsonb));
end;
$$;
revoke execute on function public.support_report(integer) from public, anon;
grant execute on function public.support_report(integer) to authenticated;

-- ---------------------------------------------------------------- проверка на данните
create or replace function public.support_checks()
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  today date := (now() at time zone 'Europe/Sofia')::date;
  res jsonb := '[]'::jsonb;
begin
  perform support_guard();

  -- Дни без дежурен (от днес до последното въведено дежурство), на отрязъци.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'duty_gap', 'church_id', c.id, 'church', c.name,
                   'text', 'Без дежурен: ' || to_char(g.s, 'DD.MM.YY') || case when g.e > g.s then '–' || to_char(g.e, 'DD.MM.YY') else '' end)
                   order by c.name, g.s)
      from (
        select church_id, min(d) s, max(d) e from (
          select x.church_id, x.d, x.d - (row_number() over (partition by x.church_id order by x.d))::int grp from (
            select m.church_id, gs::date d
              from (select church_id, max(end_date) mx from duties group by church_id) m
              cross join lateral generate_series(today, m.mx, interval '1 day') gs
             where not exists (select 1 from duties du where du.church_id = m.church_id and gs::date between du.start_date and du.end_date)
          ) x) y group by church_id, grp) g
      join churches c on c.id = g.church_id and not coalesce(c.is_demo, false)), '[]'::jsonb);

  -- Дежурен, който е в одобрена почивка.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'duty_leave', 'church_id', c.id, 'church', c.name,
                   'text', p.full_name || ' е дежурен ' || to_char(du.start_date, 'DD.MM') || '–' || to_char(du.end_date, 'DD.MM.YY')
                           || ', а е в почивка ' || to_char(l.start_date, 'DD.MM') || '–' || to_char(l.end_date, 'DD.MM.YY'))
                   order by c.name, du.start_date)
      from duties du
      join leave_requests l on l.church_id = du.church_id and l.user_id = du.user_id and l.status = 'approved'
                           and l.start_date <= du.end_date and l.end_date >= du.start_date
      join churches c on c.id = du.church_id and not coalesce(c.is_demo, false)
      join profiles p on p.id = du.user_id
     where du.end_date >= today), '[]'::jsonb);

  -- Застъпени дежурства.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'duty_overlap', 'church_id', c.id, 'church', c.name,
                   'text', 'Застъпени дежурства: ' || p1.full_name || ' ' || to_char(a.start_date, 'DD.MM') || '–' || to_char(a.end_date, 'DD.MM')
                           || ' и ' || p2.full_name || ' ' || to_char(b.start_date, 'DD.MM') || '–' || to_char(b.end_date, 'DD.MM.YY'))
                   order by c.name, a.start_date)
      from duties a join duties b on b.church_id = a.church_id and b.id > a.id
                                 and b.start_date <= a.end_date and b.end_date >= a.start_date
      join churches c on c.id = a.church_id and not coalesce(c.is_demo, false)
      join profiles p1 on p1.id = a.user_id join profiles p2 on p2.id = b.user_id
     where a.end_date >= today or b.end_date >= today), '[]'::jsonb);

  -- Предстояща служба на храма без свещеник в храма (излязъл, канцелария или чака).
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'event_assignee', 'church_id', c.id, 'church', c.name,
                   'text', 'Служба на ' || to_char(e.starts_at at time zone 'Europe/Sofia', 'DD.MM.YY HH24:MI')
                           || ' е на човек, който не е свещеник в храма'))
      from events e
      join churches c on c.id = e.church_id and not coalesce(c.is_demo, false)
     where e.starts_at > now() and e.visibility = 'church'
       and not exists (select 1 from church_members m where m.church_id = e.church_id and m.user_id = e.assignee_id
                          and m.status = 'active' and m.role in ('manager', 'priest'))), '[]'::jsonb);

  -- Пропуснат номер в касовите книги.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'cash_gap', 'church_id', c.id, 'church', c.name,
                   'text', 'Липсва номер ' || g.n || ' в ' || case g.book when 'income' then 'приходната' when 'expense' then 'разходната' else 'преводната' end || ' книга'))
      from (select x.church_id, x.book, gs n
              from (select church_id, book, max(number) mx from cash_entries where number is not null group by 1, 2) x
              cross join lateral generate_series(1, x.mx) gs
             where not exists (select 1 from cash_entries e where e.church_id = x.church_id and e.book = x.book and e.number = gs)) g
      join churches c on c.id = g.church_id and not coalesce(c.is_demo, false)), '[]'::jsonb);

  -- Отрицателно количество в склада.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'stock_negative', 'church_id', c.id, 'church', c.name,
                   'text', 'Отрицателно количество: ' || s.item || ' = ' || s.q))
      from (select church_id, item, sum(qty) q from stock_moves where status = 'approved' group by 1, 2 having sum(qty) < 0) s
      join churches c on c.id = s.church_id and not coalesce(c.is_demo, false)), '[]'::jsonb);

  -- Заявка за влизане, чакаща повече от 3 дни.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'join_pending', 'church_id', c.id, 'church', c.name,
                   'text', p.full_name || ' чака одобрение от ' || to_char(m.joined_at at time zone 'Europe/Sofia', 'DD.MM.YY')))
      from church_members m
      join churches c on c.id = m.church_id and not coalesce(c.is_demo, false)
      join profiles p on p.id = m.user_id
     where m.status = 'pending' and m.joined_at < now() - interval '3 days'), '[]'::jsonb);

  -- Почивка, която още чака, а вече е започнала.
  res := res || coalesce((select jsonb_agg(jsonb_build_object('kind', 'leave_pending', 'church_id', c.id, 'church', c.name,
                   'text', 'Почивката на ' || p.full_name || ' от ' || to_char(l.start_date, 'DD.MM.YY') || ' още чака одобрение'))
      from leave_requests l
      join churches c on c.id = l.church_id and not coalesce(c.is_demo, false)
      join profiles p on p.id = l.user_id
     where l.status = 'pending' and l.start_date <= today and l.end_date >= today), '[]'::jsonb);

  return res;
end;
$$;
revoke execute on function public.support_checks() from public, anon;
grant execute on function public.support_checks() to authenticated;

-- ---------------------------------------------------------------- подробности за грешка
-- Последните 5 случая на една група грешки (както ги групира таблото):
-- пълен текст, стек, устройства и действията на човека 30 мин преди това.
create or replace function public.support_error_detail(p_build integer, p_screen text, p_message text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
begin
  perform support_guard();
  return coalesce((select jsonb_agg(x order by (x->>'at') desc) from (
    select jsonb_build_object(
      'at', a.at, 'build', a.build, 'screen', a.screen, 'message', a.message, 'stack', a.stack,
      'user_id', a.user_id, 'name', (select full_name from profiles where id = a.user_id),
      'roles', (select string_agg(case when m.role = 'manager' then 'председател' when m.role = 'office' then 'канцелария'
                                       when 'cash' = any (m.permissions) then 'касиер' else 'свещеник' end, ', ')
                  from church_members m where m.user_id = a.user_id and m.status = 'active'),
      'devices', (select string_agg(distinct platform, ', ') from device_tokens where user_id = a.user_id),
      'before', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'action', l.action) order by l.at)
                            from activity_log l where l.actor_id = a.user_id
                             and l.at between a.at - interval '30 minutes' and a.at + interval '1 minute'), '[]'::jsonb)) x
      from app_errors a
     where a.build is not distinct from p_build and a.screen is not distinct from p_screen
       and left(split_part(a.message, E'\n', 1), 160) = p_message
     order by a.at desc limit 5) s), '[]'::jsonb);
end;
$$;
revoke execute on function public.support_error_detail(integer, text, text) from public, anon;
grant execute on function public.support_error_detail(integer, text, text) to authenticated;

-- ---------------------------------------------------------------- човек: известия, действия, грешки
create or replace function public.support_person_extra(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
begin
  perform support_guard();
  return jsonb_build_object(
    'devices', coalesce((select jsonb_agg(jsonb_build_object('platform', platform, 'at', updated_at,
                           'push_at', last_push_at, 'push_ok', last_push_ok, 'push_error', last_push_error) order by updated_at desc)
                           from device_tokens where user_id = p_user), '[]'::jsonb),
    'actions', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'action', l.action, 'church', c.name) order by l.at desc)
                           from (select * from activity_log where actor_id = p_user order by at desc limit 40) l
                           left join churches c on c.id = l.church_id), '[]'::jsonb),
    'errors', coalesce((select jsonb_agg(jsonb_build_object('at', at, 'build', build, 'screen', screen,
                           'message', left(split_part(message, E'\n', 1), 160)) order by at desc)
                           from (select * from app_errors where user_id = p_user order by at desc limit 10) e), '[]'::jsonb));
end;
$$;
revoke execute on function public.support_person_extra(uuid) from public, anon;
grant execute on function public.support_person_extra(uuid) to authenticated;

-- ---------------------------------------------------------------- поправки в касата
create or replace function public.support_cash_changes(p_days integer)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  since timestamptz := now() - make_interval(days => greatest(1, least(coalesce(p_days, 30), 366)));
begin
  perform support_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('church_id', c.id, 'church', c.name, 'edits', x.edits, 'deletes', x.deletes,
                     'entries', (select count(*) from cash_entries e where e.church_id = c.id and e.created_at > since),
                     'last', x.last) order by x.edits + x.deletes desc)
      from (select church_id, count(*) filter (where action = 'edit') edits, count(*) filter (where action = 'delete') deletes,
                   max(changed_at) last
              from cash_entry_changes where changed_at > since group by church_id) x
      join churches c on c.id = x.church_id and not coalesce(c.is_demo, false)), '[]'::jsonb);
end;
$$;
revoke execute on function public.support_cash_changes(integer) from public, anon;
grant execute on function public.support_cash_changes(integer) to authenticated;

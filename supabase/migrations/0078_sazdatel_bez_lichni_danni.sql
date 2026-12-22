-- Създателят не вижда лични данни от събитията: в дневника остават само
-- видът, датата и часът („Погребение · 22.12 12:00“). Заглавието „за кого“
-- и причината при отказ се режат тук, в сървъра, и при старите записи.
-- Хората в храма виждат всичко както досега – това е само дневникът на създателя.

create or replace function public.creator_activity(p_user uuid default null, p_church uuid default null, p_limit integer default 150)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(x order by (x->>'at') desc) from (
    select jsonb_build_object('at', l.at, 'action', l.action,
             -- Касата: само видът (приход/разход/движение), без суми и бележки.
             'details', case when l.action in ('Нов запис в касата', 'Сторно в касата', 'Върна запис')
                               or l.action like 'Одобри запис%'
                             then substring(l.details from '^(приход|разход|движение)')
                             -- Събитията: само вид, дата и час – без „за кого“, имена и причини.
                             when l.details ~ '^[^·]+ · [0-9]{2}\.[0-9]{2} [0-9]{2}:[0-9]{2}'
                             then substring(l.details from '^[^·]+ · [0-9]{2}\.[0-9]{2} [0-9]{2}:[0-9]{2}')
                             else l.details end,
             'actor', coalesce(pa.full_name, case when l.actor_id is null then 'система' else '—' end),
             'target', case when l.target_id is distinct from l.actor_id then pt.full_name end,
             'church', c.name,
             'by_creator', l.actor_id in (select user_id from app_creators)) x
      from activity_log l
      left join profiles pa on pa.id = l.actor_id
      left join profiles pt on pt.id = l.target_id
      left join churches c on c.id = l.church_id
     where (p_user is null or l.actor_id = p_user or l.target_id = p_user)
       and (p_church is null or l.church_id = p_church)
     order by l.at desc
     limit least(greatest(coalesce(p_limit, 150), 1), 500)) q), '[]'::jsonb);
end;
$$;

-- „Виж като него“: предстоящите събития също без „за кого“.
create or replace function public.creator_view_as(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  today date := (now() at time zone 'Europe/Sofia')::date;
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'name', (select full_name from profiles where id = p_user),
    'username', (select username from profiles where id = p_user),
    'build', (select build from app_versions where user_id = p_user),
    'seen_at', (select seen_at from app_versions where user_id = p_user),
    'tokens', (select count(*) from device_tokens where user_id = p_user),
    'privacy_ok', coalesce((select privacy_version > 0 from profiles where id = p_user), false),
    'must_change_password', exists (select 1 from password_resets where user_id = p_user and changed_at is null),
    'suspended_at', (select suspended_at from profiles where id = p_user),
    'churches', coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'status', m.status,
        'role', case when m.role = 'manager' then 'председател' when 'cash' = any (m.permissions) then 'касиер' else 'свещеник' end,
        -- какво чака от него (ако е председател / касиер)
        'join_pending', case when m.role = 'manager' then
             (select count(*) from church_members x where x.church_id = c.id and x.status = 'pending') end,
        'leaves_pending', case when m.role = 'manager' then
             (select count(*) from leave_requests l where l.church_id = c.id and l.status = 'pending') end,
        'swaps_pending', case when m.role = 'manager' then
             (select count(*) from duty_swaps s where s.church_id = c.id and s.status = 'chair') end,
        'cash_pending', case when m.role = 'manager' or 'cash' = any (m.permissions) then
             (select count(*) from cash_entries e where e.church_id = c.id and e.status = 'pending' and e.created_by <> p_user) end,
        'chat_unread', (select count(*) from chat_messages cm
                         where cm.church_id = c.id and cm.sender_id is distinct from p_user
                           and (cm.recipient_id is null or cm.recipient_id = p_user)
                           and cm.created_at > coalesce((select r.read_at from chat_reads r
                                where r.user_id = p_user and r.church_id = c.id
                                  and r.thread = case when cm.recipient_id is null then 'c' else cm.sender_id::text end),
                              '-infinity'))
      ) order by c.name)
      from church_members m join churches c on c.id = m.church_id where m.user_id = p_user), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(jsonb_build_object(
        'at', e.starts_at, 'kind', kind_bg(e.kind), 'church', c.name,
        'assignment', e.assignment_status, 'mine', e.owner_id = p_user and e.assignee_id <> p_user) order by e.starts_at)
      from events e join churches c on c.id = e.church_id
     where (e.assignee_id = p_user or e.owner_id = p_user) and e.status = 'planned'
       and e.starts_at >= now() - interval '2 hours' and e.starts_at < now() + interval '14 days'), '[]'::jsonb),
    'leaves', coalesce((select jsonb_agg(jsonb_build_object(
        'from', l.start_date, 'to', l.end_date, 'status', l.status, 'unseen', l.decision_seen_at is null and l.status <> 'pending')
        order by l.start_date desc)
      from leave_requests l where l.user_id = p_user and l.end_date >= today - 30), '[]'::jsonb),
    'duties', coalesce((select jsonb_agg(jsonb_build_object('from', d.start_date, 'to', d.end_date, 'church', c.name)
        order by d.start_date)
      from (select * from duties where user_id = p_user and end_date >= today order by start_date limit 4) d
      join churches c on c.id = d.church_id), '[]'::jsonb),
    'cards', jsonb_build_object(
      'announcements', coalesce((select jsonb_agg(a.title order by a.created_at)
          from announcements a
         where not exists (select 1 from announcement_seen s where s.announcement_id = a.id and s.user_id = p_user)
           and (a.recipient_id = p_user
                or (a.recipient_id is null and (a.church_id is null
                    or exists (select 1 from church_members m where m.church_id = a.church_id and m.user_id = p_user and m.status = 'active'))))),
        '[]'::jsonb),
      'cash_returned', (select count(*) from cash_entries e where e.created_by = p_user and e.status = 'returned' and e.return_seen_at is null),
      'to_confirm', (select count(*) from events e where e.assignee_id = p_user and e.assignment_status = 'pending' and e.status = 'planned'))
  );
end;
$$;

-- „Кайрос в числа“ → „Обобщение“: числата за храмове, събития, каса, склад и
-- почивки – само за истинските храмове (без примерния, чиито данни са измислени).
-- Примерният храм остава видим в „Храмове“.

create or replace function public.creator_stats()
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
declare
  res jsonb;
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  res := public.creator_stats_base();
  res := jsonb_set(res, '{totals}', (res->'totals') || jsonb_build_object(
    'churches',        (select count(*) from churches where not is_demo),
    'events',          (select count(*) from events e join churches c on c.id = e.church_id and not c.is_demo),
    'events_7',        (select count(*) from events e join churches c on c.id = e.church_id and not c.is_demo
                         where e.created_at >= now() - interval '7 days'),
    'events_30',       (select count(*) from events e join churches c on c.id = e.church_id and not c.is_demo
                         where e.created_at >= now() - interval '30 days'),
    'events_upcoming', (select count(*) from events e join churches c on c.id = e.church_id and not c.is_demo
                         where e.starts_at >= now() and coalesce(e.status, 'planned') = 'planned'),
    'events_done',     (select count(*) from events e join churches c on c.id = e.church_id and not c.is_demo
                         where e.status = 'done'),
    'cash',            (select count(*) from cash_entries x join churches c on c.id = x.church_id and not c.is_demo),
    'cash_30',         (select count(*) from cash_entries x join churches c on c.id = x.church_id and not c.is_demo
                         where x.created_at >= now() - interval '30 days'),
    'cash_pending',    (select count(*) from cash_entries x join churches c on c.id = x.church_id and not c.is_demo
                         where x.status = 'pending'),
    'stock',           (select count(*) from stock_moves x join churches c on c.id = x.church_id and not c.is_demo),
    'stock_30',        (select count(*) from stock_moves x join churches c on c.id = x.church_id and not c.is_demo
                         where x.created_at >= now() - interval '30 days'),
    'leaves',          (select count(*) from leave_requests x join churches c on c.id = x.church_id and not c.is_demo),
    'leaves_pending',  (select count(*) from leave_requests x join churches c on c.id = x.church_id and not c.is_demo
                         where x.status = 'pending')));
  res := jsonb_set(res, '{events_by_kind}', coalesce((select jsonb_object_agg(kind, n) from
                        (select e.kind, count(*) n from events e join churches c on c.id = e.church_id and not c.is_demo
                          where e.created_at >= now() - interval '30 days' group by e.kind) k), '{}'::jsonb));
  return res || jsonb_build_object(
    'notify', jsonb_build_object(
      'd1', public.creator_notify_window(interval '1 day'),
      'd7', public.creator_notify_window(interval '7 days'),
      'since', (select min(at) from notify_log)),
    'notify_by_type', coalesce((select jsonb_object_agg(type, n) from
                        (select type, sum(coalesce((info->>'sent')::int, 0)) n from notify_log
                          where at >= now() - interval '7 days' and status = 200 and type <> 'smoke'
                          group by type) k where n > 0), '{}'::jsonb),
    'notify_failed', coalesce((select jsonb_agg(jsonb_build_object(
                          'at', at, 'type', type, 'status', status,
                          'error', coalesce(info->>'error', 'fcm'),
                          'fcm', (select coalesce(jsonb_agg(e), '[]'::jsonb)
                                    from jsonb_array_elements(coalesce(info->'fcm_errors', '[]'::jsonb)) e
                                   where e::text <> '404')) order by at desc)
                        from (select * from notify_log
                               where public.notify_is_error(type, status, info)
                               order by at desc limit 8) f), '[]'::jsonb)
  );
end;
$$;

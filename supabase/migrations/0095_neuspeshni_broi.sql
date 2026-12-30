-- „Неуспешни известия“ в отчета: броят се направо тук, без самопроверката при пускане
-- (smoke). Страницата „Поддръжка“ взима числата от тази функция.
create or replace function public.support_notify_counts(p_hours integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  h integer := greatest(1, least(coalesce(p_hours, 24), 24 * 366));
  t0 timestamptz := now() - make_interval(hours => h);
  tp timestamptz := now() - make_interval(hours => 2 * h);
begin
  perform support_guard();
  return jsonb_build_object(
    'cur', (select count(*) from notify_log where at > t0 and status >= 300 and type is distinct from 'smoke'),
    'prev', (select count(*) from notify_log where at > tp and at <= t0 and status >= 300 and type is distinct from 'smoke'),
    'smoke', (select count(*) from notify_log where at > t0 and status >= 300 and type = 'smoke'));
end;
$$;
revoke all on function public.support_notify_counts(integer) from public, anon;
grant execute on function public.support_notify_counts(integer) to authenticated;

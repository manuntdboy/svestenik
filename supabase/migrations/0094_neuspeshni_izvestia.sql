-- „Поддръжка“ → Отчет: при натискане на „Неуспешни известия“ – всяко едно:
-- кога, вид, код и краткият резултат от сървъра (в notify_log няма лични данни).
-- Връща и самопроверките при пускане (smoke), отбелязани, за да се види
-- дали отчетът не ги брои по погрешка.
create or replace function public.support_notify_failures(p_hours integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  h integer := greatest(1, least(coalesce(p_hours, 24), 24 * 366));
begin
  perform support_guard();
  return coalesce((select jsonb_agg(jsonb_build_object('at', at, 'type', type, 'status', status, 'info', info,
                                                       'smoke', type = 'smoke') order by at desc)
                     from (select at, type, status, info from notify_log
                            where at > now() - make_interval(hours => h) and status >= 300
                            order by at desc limit 200) x), '[]'::jsonb);
end;
$$;
revoke all on function public.support_notify_failures(integer) from public, anon;
grant execute on function public.support_notify_failures(integer) to authenticated;

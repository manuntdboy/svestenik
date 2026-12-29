-- Отчет: посещенията на сайта се броят по дни – „сега“ са дните след началото
-- на периода (за 24 ч – само днес), „преди“ – същия брой дни преди това.
-- Неуспешните известия са без самопроверката при пускане (smoke).
do $$
declare src text;
begin
  select pg_get_functiondef('public.support_report(integer)'::regprocedure) into src;
  src := replace(src,
    $a$(select coalesce(sum(n), 0) from site_hits where day >= (t0 at time zone 'Europe/Sofia')::date),$a$,
    $a$(select coalesce(sum(n), 0) from site_hits where day > (t0 at time zone 'Europe/Sofia')::date),$a$);
  src := replace(src,
    $a$(select coalesce(sum(n), 0) from site_hits where day >= (tp at time zone 'Europe/Sofia')::date
                                                         and day < (t0 at time zone 'Europe/Sofia')::date)$a$,
    $a$(select coalesce(sum(n), 0) from site_hits where day > (tp at time zone 'Europe/Sofia')::date
                                                         and day <= (t0 at time zone 'Europe/Sofia')::date)$a$);
  -- Самопроверката при пускане нарочно праща грешна заявка – не е неуспешно известие.
  src := replace(src, $a$from notify_log where at > t0 and status >= 300$a$, $a$from notify_log where at > t0 and status >= 300 and type <> 'smoke'$a$);
  src := replace(src, $a$from notify_log where at > tp and at <= t0 and status >= 300$a$, $a$from notify_log where at > tp and at <= t0 and status >= 300 and type <> 'smoke'$a$);
  if src not like '%type <> ''smoke''%' then raise exception 'support_report: не намерих известията'; end if;
  if src not like '%day > (t0 at time zone%' or src not like '%day <= (t0 at time zone%' then
    raise exception 'support_report: не намерих реда за сайта';
  end if;
  execute src;
end $$;

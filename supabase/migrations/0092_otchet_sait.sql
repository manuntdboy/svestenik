-- Отчет: посещенията на сайта се броят по дни – „сега“ са дните след началото
-- на периода (за 24 ч – само днес), „преди“ – същия брой дни преди това.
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
  if src not like '%day > (t0 at time zone%' or src not like '%day <= (t0 at time zone%' then
    raise exception 'support_report: не намерих реда за сайта';
  end if;
  execute src;
end $$;

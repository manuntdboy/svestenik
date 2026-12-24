-- Дневникът на създателя: при склада – „Свещи 0,20 € · 34“ вместо „candle_020 · 34“.
-- Важи и за старите редове (преобразува се при четене).

create or replace function public.stock_item_bg(code text)
returns text language sql immutable set search_path = public as $$
  select case code
    when 'candle_020' then 'Свещи 0,20 €'
    when 'candle_050' then 'Свещи 0,50 €'
    when 'candle_1' then 'Свещи 1 €'
    when 'candle_2' then 'Свещи 2 €'
    when 'candle_4' then 'Свещи 4 €'
    when 'cert_baptism' then 'Кръщелни свидетелства'
    when 'cert_wedding' then 'Венчални свидетелства'
    when 'diploma' then 'Грамоти'
    else code end;
$$;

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
                             -- Склад: името на артикула вместо вътрешния код.
                             when l.action like 'Склад:%'
                             then public.stock_item_bg(split_part(l.details, ' · ', 1))
                                  || substr(l.details, length(split_part(l.details, ' · ', 1)) + 1)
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

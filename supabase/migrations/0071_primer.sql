-- Примерен храм за представяния: измислени свещеници и данни около днешната
-- дата. Пълни се само от функцията demo (създателя) – с ключа на сървъра.

alter table public.churches add column if not exists is_demo boolean not null default false;

create or replace function public.demo_seed(p_church uuid, p_users uuid[])
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  today date := (now() at time zone 'Europe/Sofia')::date;
  u1 uuid := p_users[1]; -- председател
  u2 uuid := p_users[2]; -- касиер
  n int := cardinality(p_users);
  d date;
  w int;
  i int;
  k text;
  ks text[] := array['krashtene','panihida','vodosvet','venchavka','krashtene','panihida','sluzhba','vodosvet','pogrebenie','maslosvet'];
  who text[] := array['Иван и Мария Петкови','за + Стоян Колев','дом на сем. Димитрови','Георги и Елена Николови',
                      'Александър Тодоров','за + Пенка Илиева','Неделна света литургия','офис на „Тракия“ ООД',
                      '+ Тодор Маринов','Анна Стефанова'];
  hours int[] := array[11, 10, 9, 16, 12, 9, 8, 10, 13, 17];
  dur int[] := array[60, 30, 45, 90, 60, 30, 150, 45, 60, 60];
  ev uuid;
  leave_from date := today + 9;
  leave_to date := today + 13;
  m date;
  num_in int := 0;
  num_out int := 0;
  rid uuid;
  oid uuid;
begin
  if n < 4 then raise exception 'bad_request'; end if;
  perform set_config('kairos.assignment', 'on', true);
  perform set_config('kairos.leave', 'on', true);
  perform set_config('kairos.seen', 'on', true);

  -- Начисто.
  delete from chat_messages where church_id = p_church;
  delete from stock_moves where church_id = p_church;
  delete from stock_prices where church_id = p_church;
  update cash_entries set reversed_by = null, reverses = null where church_id = p_church;
  delete from cash_entries where church_id = p_church;
  delete from cash_periods where church_id = p_church;
  delete from events where church_id = p_church;
  delete from duties where church_id = p_church;
  delete from leave_requests where church_id = p_church;
  delete from activity_log where church_id = p_church;

  update churches set cash_enabled = true, stock_enabled = true, is_demo = true where id = p_church;
  insert into cash_settings (church_id, limit_eur, has_bank, approvals_off) values (p_church, 100, false, false)
  on conflict (church_id) do update set limit_eur = 100, has_bank = false, approvals_off = false;

  for i in 1..n loop
    insert into church_members (church_id, user_id, role, status, permissions)
    values (p_church, p_users[i], case when i = 1 then 'manager' else 'priest' end, 'active',
            case when i = 2 then array['cash'] else '{}'::text[] end)
    on conflict (church_id, user_id) do update
      set role = excluded.role, status = 'active', permissions = excluded.permissions;
    update profiles set primary_church = p_church where id = p_users[i];
  end loop;

  -- Дежурства: по седмица, на смени (5 седмици назад – 6 напред).
  for w in -5..6 loop
    d := date_trunc('week', today)::date + w * 7;
    insert into duties (church_id, user_id, start_date, end_date, created_by)
    values (p_church, p_users[1 + ((w + 50) % n)], d, d + 6, u1);
  end loop;

  -- Почивки: една одобрена (за свещеник 4), една чака (за свещеник 3).
  insert into leave_requests (church_id, user_id, start_date, end_date, note, status, decided_by, decided_at)
  values (p_church, p_users[4], leave_from, leave_to, 'Семейно пътуване', 'approved', u1, now() - interval '2 days');
  insert into leave_requests (church_id, user_id, start_date, end_date, note, status)
  values (p_church, p_users[3], today + 20, today + 22, 'Лични причини', 'pending');

  -- Събития: 3 седмици назад (извършени) и 3 напред.
  for i in -21..21 loop
    d := today + i;
    if (i % 2 = 0 or extract(dow from d) in (0, 6)) then
      k := ks[1 + ((i + 40) % 10)];
      w := 1 + ((i + 41) % n);
      if p_users[w] = p_users[4] and d between leave_from and leave_to then w := 1; end if;
      insert into events (owner_id, church_id, kind, starts_at, duration_minutes, for_whom, visibility, status,
                          assignee_id, outside_church, contact_phone)
      values (u1, p_church, k,
              ((d + make_interval(hours => hours[1 + ((i + 40) % 10)])) at time zone 'Europe/Sofia'),
              dur[1 + ((i + 40) % 10)], who[1 + ((i + 40) % 10)], 'church',
              case when d < today then 'done' else 'planned' end,
              p_users[w], k in ('vodosvet', 'maslosvet'), '0888 000 0' || lpad(((i + 21) % 100)::text, 2, '0'))
      returning id into ev;
      -- Две предстоящи чакат „ОК“ от свещеника; останалите са потвърдени.
      update events set assignment_status = case when i in (3, 6) then 'pending' else 'accepted' end,
             seen_at = case when i in (3, 6) then null else now() end
       where id = ev;
    end if;
  end loop;

  -- Склад: цени и зареждане преди 2 месеца.
  insert into stock_prices (church_id, item, price) values
    (p_church, 'candle_020', 0.20), (p_church, 'candle_050', 0.50), (p_church, 'candle_1', 1),
    (p_church, 'candle_2', 2), (p_church, 'candle_4', 4),
    (p_church, 'cert_baptism', 10), (p_church, 'cert_wedding', 15), (p_church, 'diploma', 30);
  insert into stock_moves (church_id, item, qty, kind, note, created_by, created_at, status, unit_price)
  select p_church, x.item, x.q, 'load', 'Доставка', u2, now() - interval '60 days', 'approved', x.p
    from (values ('candle_020', 2000, 0.08), ('candle_050', 1500, 0.2), ('candle_1', 800, 0.45),
                 ('candle_2', 300, 0.9), ('candle_4', 120, 1.8),
                 ('cert_baptism', 40, 2), ('cert_wedding', 30, 3), ('diploma', 15, 6)) x(item, q, p);

  -- Каса: 2 месеца назад – сега. Номерата – поред в книгата.
  for i in 0..2 loop
    m := (date_trunc('month', today) - make_interval(months => 2 - i))::date;
    for d in select g::date from generate_series(m, least(m + interval '1 month' - interval '1 day', today), interval '1 day') g loop
      if extract(dow from d) = 0 then
        num_in := num_in + 1;
        insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                                  status, auto_reason, decided_by, decided_at, note)
        values (p_church, 'income', num_in, 180 + (extract(day from d)::int * 7) % 90, 'cash', 'Свещи', d, u2,
                'approved', 'holder', u2, d, 'Неделна продажба');
        num_in := num_in + 1;
        insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                                  status, auto_reason, decided_by, decided_at)
        values (p_church, 'income', num_in, 60 + (extract(day from d)::int * 5) % 40, 'cash', 'Записки и помени', d, u2,
                'approved', 'holder', u2, d);
      elsif extract(dow from d) = 3 then
        num_in := num_in + 1;
        insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                                  status, auto_reason, decided_by, decided_at, donor)
        values (p_church, 'income', num_in, 50 + (extract(day from d)::int * 3) % 60, 'cash', 'Треби', d, u2,
                'approved', 'holder', u2, d, null);
      end if;
    end loop;
    -- Разходи за месеца.
    for k in select unnest(array['Заплати и възнаграждения', 'Ток', 'Вода', 'Свещи (доставка)']) loop
      d := least(m + case k when 'Ток' then 9 when 'Вода' then 11 when 'Заплати и възнаграждения' then 4 else 18 end, today);
      num_out := num_out + 1;
      insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                                status, auto_reason, decided_by, decided_at, note)
      values (p_church, 'expense', num_out,
              case k when 'Ток' then 142.6 + i * 11 when 'Вода' then 38.4 + i * 3
                     when 'Заплати и възнаграждения' then 600 else 310 end,
              'cash', k, d, u2, 'approved', 'holder', u1, d,
              case k when 'Заплати и възнаграждения' then 'Църковен служител' else null end)
      returning id into oid;
    end loop;
    -- Дарение веднъж в месеца.
    num_in := num_in + 1;
    insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                              status, auto_reason, decided_by, decided_at, donor)
    values (p_church, 'income', num_in, 200 + i * 50, 'cash', 'Дарение', least(m + 14, today), u2,
            'approved', 'holder', u2, least(m + 14, today), 'Сем. Петкови');
  end loop;

  -- Един сторниран разход (сбъркана сума) и един приход, който чака одобрение.
  num_out := num_out + 1;
  insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                            status, auto_reason, decided_by, decided_at, note)
  values (p_church, 'expense', num_out, 95, 'cash', 'Ремонти и поддръжка', today - 3, u2, 'approved', 'holder', u1,
          today - 3, 'Ремонт на камбаната – сбъркана сума')
  returning id into oid;
  num_out := num_out + 1;
  insert into cash_entries (church_id, book, number, amount, account, category, entry_date, created_by,
                            status, auto_reason, decided_by, decided_at, note, reverses)
  values (p_church, 'expense', num_out, -95, 'cash', 'Ремонти и поддръжка', today - 2, u2, 'approved', 'holder', u1,
          today - 2, 'Сторно', oid)
  returning id into rid;
  update cash_entries set reversed_by = rid where id = oid;
  insert into cash_entries (church_id, book, amount, account, category, entry_date, created_by, status, note)
  values (p_church, 'income', 120, 'cash', 'Треби', today, p_users[3], 'pending', 'Кръщене – предадено от о. Стефан');

  -- Месецът преди 2 месеца е приключен.
  insert into cash_periods (church_id, month, status, requested_by, requested_at, approved_by, approved_at)
  values (p_church, (date_trunc('month', today) - interval '2 months')::date, 'closed', u2, now() - interval '30 days',
          u1, now() - interval '29 days');

  -- Чат.
  insert into chat_messages (church_id, sender_id, body, created_at) values
    (p_church, u1, 'Отци, в неделя след литургията – кратко събрание за празника.', now() - interval '3 days'),
    (p_church, p_users[3], 'Благословете, ще бъда.', now() - interval '3 days' + interval '20 minutes'),
    (p_church, u2, 'Свещите от 2 лв. свършват – поръчах нови, идват в сряда.', now() - interval '1 day'),
    (p_church, p_users[4], 'Благодаря! В петък съм в почивка, о. Николай ще ме замести на панихидата.', now() - interval '5 hours'),
    (p_church, u1, 'Добре, записах го в календара.', now() - interval '4 hours');
end;
$$;

revoke execute on function public.demo_seed(uuid, uuid[]) from public, anon, authenticated;

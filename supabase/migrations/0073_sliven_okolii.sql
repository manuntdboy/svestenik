-- Околиите на Сливенска епархия. Епархийският център „Сливен“ вече съществува
-- и играе ролята на Сливенската духовна околия (както „Стара Загора“).
do $$
declare
  d uuid;
  v text;
  i int := 0;
begin
  select id into d from dioceses where name = 'Сливенска епархия';
  if d is null then return; end if;
  foreach v in array array['Бургаска', 'Ямболска', 'Тополовградска', 'Карнобатска', 'Котелска', 'Малкотърновска']
  loop
    i := i + 1;
    insert into vicariates (diocese_id, name, sort) values (d, v || ' духовна околия', i)
      on conflict (diocese_id, name) do nothing;
  end loop;
end $$;

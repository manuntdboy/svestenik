-- Околиите на Софийска епархия. Епархийският център „София“ вече съществува
-- и играе ролята на Софийската духовна околия (пряко подчинена на митрополита).
do $$
declare
  d uuid;
  v text;
  i int := 0;
begin
  select id into d from dioceses where name = 'Софийска епархия';
  if d is null then return; end if;
  foreach v in array array['Самоковска', 'Ихтиманска', 'Дупнишка', 'Радомирска', 'Кюстендилска', 'Трънска', 'Годечка']
  loop
    i := i + 1;
    insert into vicariates (diocese_id, name, sort) values (d, v || ' духовна околия', i)
      on conflict (diocese_id, name) do nothing;
  end loop;
end $$;

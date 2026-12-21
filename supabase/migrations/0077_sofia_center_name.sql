-- Епархийският център на Софийска епархия се казва „Софийска духовна околия“
-- (пряко подчинена на митрополита), както я пише митрополията.
update vicariates set name = 'Софийска духовна околия'
 where is_center and name = 'София'
   and diocese_id = (select id from dioceses where name = 'Софийска епархия')
   and not exists (select 1 from vicariates v join dioceses d on d.id = v.diocese_id
                    where d.name = 'Софийска епархия' and v.name = 'Софийска духовна околия');

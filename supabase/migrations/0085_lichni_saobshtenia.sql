-- =====================================================================
-- Лични съобщения от Кайрос до един човек.
--  * създателят пише до един човек; той вижда картата и получава известие;
--  * под картата има „Отговори“ – отговорът идва в „Отзиви“ с връзка към
--    съобщението;
--  * в „Изпратени“ се вижда до кого е и кога е прочетено.
-- =====================================================================

alter table public.announcements add column can_reply boolean not null default false;
alter table public.feedback add column announcement_id uuid references public.announcements (id) on delete set null;

-- Отговор само на лично съобщение до самия човек.
drop policy if exists feedback_insert on public.feedback;
create policy feedback_insert on public.feedback for insert to authenticated
  with check (user_id = auth.uid()
              and (announcement_id is null
                   or exists (select 1 from public.announcements a
                               where a.id = announcement_id and a.recipient_id = auth.uid() and a.can_reply)));

create or replace function public.creator_message(p_user uuid, p_title text, p_body text)
returns public.announcements language plpgsql security definer set search_path = public, extensions as $$
declare
  r announcements;
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  if p_user is null or p_user = auth.uid() or not exists (select 1 from profiles where id = p_user) then
    raise exception 'not_found';
  end if;
  insert into announcements (church_id, recipient_id, title, body, created_by, can_reply)
  values (null, p_user, trim(p_title), nullif(trim(p_body), ''), auth.uid(), true)
  returning * into r;
  insert into announcement_seen (announcement_id, user_id) values (r.id, auth.uid());
  return r;
end;
$$;
revoke execute on function public.creator_message(uuid, text, text) from public, anon;
grant execute on function public.creator_message(uuid, text, text) to authenticated;

create or replace function public.creator_extra()
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not public.is_creator() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'min_build', (select min_build from app_config),
    'errors_24', (select count(*) from app_errors where at > now() - interval '1 day'),
    'errors_7', (select count(*) from app_errors where at > now() - interval '7 days'),
    'errors', coalesce((select jsonb_agg(x order by x->>'at' desc) from (
        select jsonb_build_object('id', e.id, 'at', e.at, 'build', e.build, 'screen', e.screen,
                                  'message', e.message, 'stack', e.stack,
                                  'user', coalesce(p.full_name, '—')) x
          from app_errors e left join profiles p on p.id = e.user_id
         order by e.at desc limit 40) q), '[]'::jsonb),
    'feedback', coalesce((select jsonb_agg(x order by x->>'at' desc) from (
        select jsonb_build_object('id', f.id, 'at', f.at, 'build', f.build, 'body', f.body, 'photo', f.photo_path,
                                  'done', f.done, 'user', coalesce(p.full_name, '—'),
                                  'rank', p.rank, 'church', c.name, 'reply_to', a.title) x
          from feedback f left join profiles p on p.id = f.user_id left join churches c on c.id = f.church_id
               left join announcements a on a.id = f.announcement_id
         order by f.at desc limit 60) q), '[]'::jsonb),
    'announcements', coalesce((select jsonb_agg(x order by x->>'at' desc) from (
        select jsonb_build_object('id', a.id, 'at', a.created_at, 'title', a.title, 'body', a.body,
                                  'church', c.name,
                                  'to', case when a.can_reply then rp.full_name end,
                                  'to_rank', case when a.can_reply then rp.rank end,
                                  'read_at', case when a.can_reply then
                                     (select s.seen_at from announcement_seen s
                                       where s.announcement_id = a.id and s.user_id = a.recipient_id) end,
                                  'replies', case when a.can_reply then
                                     (select count(*) from feedback f where f.announcement_id = a.id) end,
                                  'seen', (select count(*) - 1 from announcement_seen s where s.announcement_id = a.id)) x
          from announcements a left join churches c on c.id = a.church_id
               left join profiles rp on rp.id = a.recipient_id
         where a.recipient_id is null or a.can_reply
         order by a.created_at desc limit 30) q), '[]'::jsonb),
    'church_settings', coalesce((select jsonb_object_agg(c.id::text, jsonb_build_object(
        'cash', c.cash_enabled, 'stock', c.stock_enabled,
        'approvals_off', coalesce((select approvals_off from cash_settings s where s.church_id = c.id), false),
        'approvals_allowed', c.approvals_toggle_allowed))
        from churches c), '{}'::jsonb)
  );
end;
$$;

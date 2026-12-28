-- „Поддръжка“ → Храмове → Дежурства: графикът и почивките на един храм (само създателят).
create or replace function public.support_duties(p_church uuid)
returns jsonb language plpgsql stable security definer set search_path = public, extensions as $$
begin
  perform public.support_guard();
  return jsonb_build_object(
    'church', (select name from churches where id = p_church),
    'duties', coalesce((select jsonb_agg(jsonb_build_object(
        'start', d.start_date, 'end', d.end_date, 'name', p.full_name, 'rank', p.rank,
        'created_at', d.created_at) order by d.start_date)
      from duties d left join profiles p on p.id = d.user_id
     where d.church_id = p_church and d.end_date >= current_date - 14), '[]'::jsonb),
    'leaves', coalesce((select jsonb_agg(jsonb_build_object(
        'start', l.start_date, 'end', l.end_date, 'name', p.full_name, 'status', l.status) order by l.start_date)
      from leave_requests l left join profiles p on p.id = l.user_id
     where l.church_id = p_church and l.end_date >= current_date - 14 and l.status in ('approved', 'pending')), '[]'::jsonb),
    'priests', coalesce((select jsonb_agg(jsonb_build_object('name', p.full_name, 'role', m.role) order by m.joined_at)
      from church_members m join profiles p on p.id = m.user_id
     where m.church_id = p_church and m.status = 'active'), '[]'::jsonb));
end;
$$;
revoke execute on function public.support_duties(uuid) from public, anon;
grant execute on function public.support_duties(uuid) to authenticated;

-- Build16 translation: atomic room joins and crash-safe reserved-credit repair.
-- The existing 20261122000000 migration ALREADY drops room_id/member_role
-- uniqueness and retains a single-host partial index. Do not reintroduce it.

create or replace function public.wave_join_translation_member(
  p_room text, p_user uuid, p_role text, p_target text
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare room_row public.translation_rooms%rowtype;
declare existing_row public.room_memberships%rowtype;
declare members_count integer;
declare is_approved boolean;
begin
  if p_user is null or p_room !~ '^WAVE[0-9]{4}$' or
       p_role not in ('host','receiver') or p_target not in ('ta','en','si') then
    return jsonb_build_object('error','invalid_member');
  end if;
  -- Serialize concurrent inserts on the same authoritative room row.
  select * into room_row from public.translation_rooms
    where room_id = p_room for update;
  if not found or room_row.status <> 'active' or room_row.expires_at <= now() then
    return jsonb_build_object('error','room_closed');
  end if;
  if (p_role='host' and room_row.owner_user_id <> p_user) or
     (p_role='receiver' and room_row.owner_user_id = p_user) then
    return jsonb_build_object('error','role_mismatch');
  end if;
  select * into existing_row from public.room_memberships
    where room_id = p_room and user_id = p_user for update;
  if found then
    if existing_row.member_role <> p_role then
      return jsonb_build_object('error','role_mismatch');
    end if;
    update public.room_memberships
      set target_language=p_target,
          connection_state='connecting',
          last_seen_at=now()
      where room_id=p_room and user_id=p_user;
    is_approved := existing_row.approved;
  else
    select count(*) into members_count
      from public.room_memberships
      where room_id=p_room
        and connection_state <> 'disconnected'
        and last_seen_at > now() - interval '90 seconds';
    if members_count >= room_row.max_participants then
      return jsonb_build_object('error','room_full');
    end if;
    is_approved := p_role='host' or room_row.access_policy <> 'approved_members';
    insert into public.room_memberships(
      room_id,user_id,member_role,target_language,approved,connection_state,last_seen_at
    ) values(p_room,p_user,p_role,p_target,is_approved,'connecting',now());
  end if;
  return jsonb_build_object('approved',is_approved,
    'max_participants',room_row.max_participants);
end $$;

revoke all on function public.wave_join_translation_member(text,uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.wave_join_translation_member(text,uuid,text,text)
  to service_role;

-- Refund only stale reservations (>10 minutes) that were never settled.
-- Row locks and status checks make it safe to retry after process/network crashes.
create or replace function public.wave_reconcile_stale_translation_credits(
  p_batch integer default 100
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare item public.wave_translation_usage%rowtype;
declare refunded_count integer := 0;
begin
  if p_batch < 1 or p_batch > 1000 then
    return jsonb_build_object('error','invalid_batch');
  end if;
  for item in select * from public.wave_translation_usage
      where status='reserved' and created_at < now()-interval '10 minutes'
      order by created_at limit p_batch for update skip locked
  loop
    update public.wave_translation_wallets set
      remaining_ms=remaining_ms+item.reserved_ms,updated_at=now()
      where user_id=item.host_user_id;
    update public.wave_translation_usage set status='refunded',settled_at=now()
      where segment_key=item.segment_key and status='reserved';
    refunded_count := refunded_count+1;
  end loop;
  return jsonb_build_object('reconciled',refunded_count);
end $$;

revoke all on function public.wave_reconcile_stale_translation_credits(integer)
  from public,anon,authenticated;
grant execute on function public.wave_reconcile_stale_translation_credits(integer)
  to service_role;

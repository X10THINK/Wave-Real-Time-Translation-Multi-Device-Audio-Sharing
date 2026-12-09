-- WAVE Live Translation group authorization and actual processed-millisecond credits.
-- Deploy only after reviewing the existing Supabase schema with `supabase db diff`.
-- This migration does NOT add any live audio/transcript storage.

alter table public.translation_rooms
  add column if not exists room_mode text not null default 'conversation'
    check (room_mode in ('conversation','broadcast'));

alter table public.room_memberships
  add column if not exists approved boolean not null default true;

create index if not exists room_memberships_approved_language_idx
  on public.room_memberships(room_id,target_language)
  where member_role='receiver' and approved = true;

-- Only a backend administrator can fund wallets. Users cannot insert or
-- change their own credit balances through Supabase Data API.
create table if not exists public.wave_translation_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  remaining_ms bigint not null default 0 check (remaining_ms >= 0),
  updated_at timestamptz not null default now()
);

create table if not exists public.wave_translation_usage (
  segment_key text primary key check (length(segment_key) between 15 and 120),
  host_user_id uuid not null references auth.users(id) on delete cascade,
  reserved_ms integer not null check (reserved_ms between 500 and 5200),
  status text not null default 'reserved' check (status in ('reserved','processed','refunded')),
  created_at timestamptz not null default now(),
  settled_at timestamptz
);

create index if not exists wave_translation_usage_host_created_idx
  on public.wave_translation_usage(host_user_id,created_at desc);

alter table public.wave_translation_wallets enable row level security;
alter table public.wave_translation_usage enable row level security;

create policy "owners can see own prepaid time"
  on public.wave_translation_wallets for select to authenticated
  using (user_id = (select auth.uid()));
create policy "owners can see own processed usage"
  on public.wave_translation_usage for select to authenticated
  using (host_user_id = (select auth.uid()));

revoke all on public.wave_translation_wallets from public,anon,authenticated;
revoke all on public.wave_translation_usage from public,anon,authenticated;
grant select on public.wave_translation_wallets to authenticated;
grant select on public.wave_translation_usage to authenticated;
grant select,insert,update on public.wave_translation_wallets to service_role;
grant select,insert,update on public.wave_translation_usage to service_role;

-- SECURITY INVOKER: only the server-side service_role may call these functions.
-- Row locking makes simultaneous sources reserve from the same wallet safely.
create or replace function public.wave_reserve_translation_credit(
  p_host uuid, p_segment text, p_duration_ms integer
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare wallet_remaining bigint;
declare previous public.wave_translation_usage%rowtype;
begin
  if p_host is null or p_duration_ms not between 500 and 5200 or
      length(p_segment) not between 15 and 120 then
    return jsonb_build_object('reserved',false);
  end if;
  select * into previous from public.wave_translation_usage
    where segment_key=p_segment;
  if found then
    return jsonb_build_object('reserved',previous.host_user_id=p_host and
      previous.reserved_ms=p_duration_ms and previous.status in ('reserved','processed'));
  end if;
  select remaining_ms into wallet_remaining
    from public.wave_translation_wallets where user_id=p_host for update;
  if not found or wallet_remaining < p_duration_ms then
    return jsonb_build_object('reserved',false);
  end if;
  update public.wave_translation_wallets
    set remaining_ms=remaining_ms-p_duration_ms,updated_at=now()
    where user_id=p_host;
  insert into public.wave_translation_usage(segment_key,host_user_id,reserved_ms)
    values(p_segment,p_host,p_duration_ms);
  return jsonb_build_object('reserved',true);
end $$;

create or replace function public.wave_settle_translation_credit(
  p_segment text, p_success boolean
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare usage_record public.wave_translation_usage%rowtype;
begin
  select * into usage_record from public.wave_translation_usage
    where segment_key=p_segment for update;
  if not found then return jsonb_build_object('settled',false); end if;
  if usage_record.status != 'reserved' then
    return jsonb_build_object('settled',true);
  end if;
  if p_success then
    update public.wave_translation_usage set status='processed',settled_at=now()
      where segment_key=p_segment;
  else
    update public.wave_translation_wallets set
      remaining_ms=remaining_ms+usage_record.reserved_ms, updated_at=now()
      where user_id=usage_record.host_user_id;
    update public.wave_translation_usage set status='refunded',settled_at=now()
      where segment_key=p_segment;
  end if;
  return jsonb_build_object('settled',true);
end $$;

revoke all on function public.wave_reserve_translation_credit(uuid,text,integer)
  from public,anon,authenticated;
revoke all on function public.wave_settle_translation_credit(text,boolean)
  from public,anon,authenticated;
grant execute on function public.wave_reserve_translation_credit(uuid,text,integer) to service_role;
grant execute on function public.wave_settle_translation_credit(text,boolean) to service_role;

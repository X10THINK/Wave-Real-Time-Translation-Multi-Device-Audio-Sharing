-- WAVE Calls MVP: additive tables + server-side call authorization.
-- Never alters existing WAVE Audio Share, Translation, Auth or media tables.
-- Dial numbers identify accounts; they are NOT authentication credentials.
create table if not exists public.wave_call_numbers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  wave_number text not null unique check (wave_number ~ '^[1-9][0-9]{11}$'),
  created_at timestamptz not null default now()
);
create table if not exists public.wave_call_sessions (
  id uuid primary key default gen_random_uuid(),
  caller_id uuid not null references auth.users(id) on delete cascade,
  callee_id uuid not null references auth.users(id) on delete cascade,
  state text not null default 'ringing'
    check (state in ('ringing','accepted','declined','ended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  expires_at timestamptz not null default (now()+interval '45 seconds'),
  constraint wave_calls_caller_ne_callee check (caller_id <> callee_id)
);
create index if not exists wave_calls_caller_created_idx
  on public.wave_call_sessions (caller_id,created_at desc);
create index if not exists wave_calls_callee_created_idx
  on public.wave_call_sessions (callee_id,created_at desc);
create index if not exists wave_calls_callee_state_idx
  on public.wave_call_sessions (callee_id,state,created_at desc);
create table if not exists public.wave_call_signals (
  id bigint generated always as identity primary key,
  call_id uuid not null references public.wave_call_sessions(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  receiver_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('offer','answer','ice')),
  payload jsonb not null check (jsonb_typeof(payload)='object'),
  created_at timestamptz not null default now()
);
create index if not exists wave_call_signal_inbox_idx
  on public.wave_call_signals (call_id,receiver_id,id);

alter table public.wave_call_numbers enable row level security;
alter table public.wave_call_sessions enable row level security;
alter table public.wave_call_signals enable row level security;

-- Users cannot claim any phone number or forge a caller/receiver record.
revoke all on public.wave_call_numbers from public,anon,authenticated;
revoke all on public.wave_call_sessions from public,anon,authenticated;
revoke all on public.wave_call_signals from public,anon,authenticated;
grant select on public.wave_call_numbers to authenticated;
grant select on public.wave_call_sessions to authenticated;
grant select on public.wave_call_signals to authenticated;

drop policy if exists wave_call_number_owner on public.wave_call_numbers;
create policy wave_call_number_owner on public.wave_call_numbers
  for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists wave_call_session_participants on public.wave_call_sessions;
create policy wave_call_session_participants on public.wave_call_sessions
  for select to authenticated using (
    (select auth.uid())=caller_id or (select auth.uid())=callee_id);
drop policy if exists wave_call_signal_receiver on public.wave_call_signals;
create policy wave_call_signal_receiver on public.wave_call_signals
  for select to authenticated using ((select auth.uid())=receiver_id);

-- Explicit rpc grants: no other public database write permissions.
create or replace function public.wave_call_get_number()
returns text language plpgsql security definer set search_path=''
as $$
declare
  uid uuid := (select auth.uid());
  already text;
  candidate text;
  tries integer;
  i integer;
begin
  if uid is null or coalesce((select auth.jwt()->>'is_anonymous'),'false')='true'
  then raise exception 'Registered WAVE account required'; end if;
  select wave_number into already from public.wave_call_numbers where user_id=uid;
  if already is not null then return already; end if;
  for tries in 1..25 loop
    candidate := (pg_catalog.floor(pg_catalog.random()*9)+1)::integer::text;
    for i in 1..11 loop
      candidate := candidate || pg_catalog.floor(pg_catalog.random()*10)::integer::text;
    end loop;
    insert into public.wave_call_numbers(user_id,wave_number)
      values(uid,candidate) on conflict do nothing;
    if found then return candidate; end if;
    select wave_number into already from public.wave_call_numbers where user_id=uid;
    if already is not null then return already; end if;
  end loop;
  raise exception 'Unable to allocate number; retry later';
end $$;

create or replace function public.wave_call_start(target_number text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare
  uid uuid := (select auth.uid());
  dest uuid;
  started uuid;
begin
  if uid is null or coalesce((select auth.jwt()->>'is_anonymous'),'false')='true'
  then raise exception 'Registered WAVE account required'; end if;
  if target_number !~ '^[1-9][0-9]{11}$'
  then raise exception 'Enter a valid 12-digit WAVE number'; end if;
  select user_id into dest from public.wave_call_numbers
    where wave_number=target_number;
  if dest is null or dest=uid
  then raise exception 'Number unavailable'; end if;
  if (select count(*) from public.wave_call_sessions
      where caller_id=uid and created_at>now()-interval '1 minute') >= 5
  then raise exception 'Too many call attempts; retry later'; end if;
  if exists (select 1 from public.wave_call_sessions
      where (caller_id=uid or callee_id=uid)
        and ((state='ringing' and expires_at>now()) or
             (state='accepted' and updated_at>now()-interval '4 hours')))
  then raise exception 'Finish your current call first'; end if;
  if exists (select 1 from public.wave_call_sessions
      where (caller_id=dest or callee_id=dest)
        and ((state='ringing' and expires_at>now()) or
             (state='accepted' and updated_at>now()-interval '4 hours')))
  then raise exception 'This WAVE user is busy'; end if;
  insert into public.wave_call_sessions(caller_id,callee_id)
    values(uid,dest) returning id into started;
  return started;
end $$;

create or replace function public.wave_call_action(call_uuid uuid, action_name text)
returns text language plpgsql security definer set search_path=''
as $$
declare
  uid uuid := (select auth.uid());
  c public.wave_call_sessions%rowtype;
  next_state text;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  select * into c from public.wave_call_sessions where id=call_uuid for update;
  if not found or (c.caller_id<>uid and c.callee_id<>uid)
  then raise exception 'Call unavailable'; end if;
  if action_name='accept' and c.callee_id=uid and
     c.state='ringing' and c.expires_at>now() then
    next_state:='accepted';
  elsif action_name='decline' and c.callee_id=uid and
    c.state='ringing' then
    next_state:='declined';
  elsif action_name='end' and c.state in ('ringing','accepted') then
    next_state:='ended';
  else
    raise exception 'Invalid call transition';
  end if;
  update public.wave_call_sessions set state=next_state,updated_at=now()
    where id=call_uuid;
  return next_state;
end $$;

create or replace function public.wave_call_peer_number(call_uuid uuid)
returns text language plpgsql security definer set search_path=''
as $$
declare
  uid uuid := (select auth.uid());
  c public.wave_call_sessions%rowtype;
  result text;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  select * into c from public.wave_call_sessions where id=call_uuid;
  if not found or (c.caller_id<>uid and c.callee_id<>uid)
  then raise exception 'Call unavailable'; end if;
  select wave_number into result from public.wave_call_numbers
    where user_id=case when c.caller_id=uid then c.callee_id else c.caller_id end;
  return result;
end $$;

create or replace function public.wave_call_signal(
  call_uuid uuid, signal_kind text, signal_payload jsonb)
returns bigint language plpgsql security definer set search_path=''
as $$
declare
  uid uuid := (select auth.uid());
  c public.wave_call_sessions%rowtype;
  receiver uuid;
  new_id bigint;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  select * into c from public.wave_call_sessions where id=call_uuid;
  if not found or (c.caller_id<>uid and c.callee_id<>uid)
  then raise exception 'Call unavailable'; end if;
  if not (c.state='accepted' or (c.state='ringing' and c.expires_at>now()))
  then raise exception 'Call not active'; end if;
  if signal_kind not in ('offer','answer','ice') or
     signal_payload is null or
     pg_catalog.jsonb_typeof(signal_payload)<>'object' or
     pg_catalog.octet_length(signal_payload::text)>25000
  then raise exception 'Invalid signaling frame'; end if;
  if signal_kind='offer' and uid<>c.caller_id then
     raise exception 'Only caller can offer'; end if;
  if signal_kind='answer' and (uid<>c.callee_id or c.state<>'accepted') then
     raise exception 'Only accepted receiver can answer'; end if;
  if (select count(*) from public.wave_call_signals
      where call_id=call_uuid and sender_id=uid)>250
  then raise exception 'Signaling limit exceeded'; end if;
  receiver:=case when uid=c.caller_id then c.callee_id else c.caller_id end;
  insert into public.wave_call_signals(call_id,sender_id,receiver_id,kind,payload)
  values(call_uuid,uid,receiver,signal_kind,signal_payload)
  returning id into new_id;
  return new_id;
end $$;

revoke all on function public.wave_call_get_number() from public,anon;
revoke all on function public.wave_call_start(text) from public,anon;
revoke all on function public.wave_call_action(uuid,text) from public,anon;
revoke all on function public.wave_call_peer_number(uuid) from public,anon;
revoke all on function public.wave_call_signal(uuid,text,jsonb) from public,anon;
grant execute on function public.wave_call_get_number() to authenticated;
grant execute on function public.wave_call_start(text) to authenticated;
grant execute on function public.wave_call_action(uuid,text) to authenticated;
grant execute on function public.wave_call_peer_number(uuid) to authenticated;
grant execute on function public.wave_call_signal(uuid,text,jsonb) to authenticated;


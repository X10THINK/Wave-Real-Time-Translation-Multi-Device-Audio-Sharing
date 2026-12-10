-- ADDITIVE WAVE Translated Calls: caller-only seconds wallet + call language.
-- Does not modify Audio Share/Translation tables, engines or their ledgers.
alter table public.wave_call_sessions
  add column if not exists caller_language text not null default 'ta'
    check (caller_language in ('ta','en','si')),
  add column if not exists callee_language text not null default 'en'
    check (callee_language in ('ta','en','si')),
  add column if not exists translated_mode boolean not null default false;

create table if not exists public.wave_call_time_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  remaining_seconds bigint not null default 0 check (remaining_seconds >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.wave_call_time_usage (
  call_id uuid not null references public.wave_call_sessions(id) on delete cascade,
  tick_key text not null check (length(tick_key) between 1 and 80),
  caller_id uuid not null references auth.users(id) on delete cascade,
  seconds integer not null default 1 check (seconds=1),
  created_at timestamptz not null default now(),
  primary key (call_id,tick_key)
);
-- Auditable, idempotent admin-only top-ups; no select policy for users.
create table if not exists public.wave_call_time_grants (
 grant_key text primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 credited_seconds integer not null check (credited_seconds > 0 and credited_seconds <= 86400),
 granted_at timestamptz not null default now()
);
alter table public.wave_call_time_grants enable row level security;
revoke all on public.wave_call_time_grants from public,anon,authenticated;
grant select,insert on public.wave_call_time_grants to service_role;
create index if not exists wave_call_time_grants_user_idx
 on public.wave_call_time_grants(user_id,granted_at desc);

create index if not exists wave_call_time_usage_caller_idx
  on public.wave_call_time_usage(caller_id,created_at desc);
alter table public.wave_call_time_wallets enable row level security;
alter table public.wave_call_time_usage enable row level security;

revoke all on public.wave_call_time_wallets from public,anon,authenticated;
revoke all on public.wave_call_time_usage from public,anon,authenticated;
grant select on public.wave_call_time_wallets to authenticated;
grant select on public.wave_call_time_usage to authenticated;
grant select,insert,update on public.wave_call_time_wallets to service_role;
grant select,insert on public.wave_call_time_usage to service_role;
-- The metering RPC locks the call row with SELECT FOR UPDATE.
grant select,update on public.wave_call_sessions to service_role;

drop policy if exists wave_call_time_wallet_owner on public.wave_call_time_wallets;
create policy wave_call_time_wallet_owner on public.wave_call_time_wallets
 for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists wave_call_time_usage_owner on public.wave_call_time_usage;
create policy wave_call_time_usage_owner on public.wave_call_time_usage
 for select to authenticated using (caller_id=(select auth.uid()));

-- No automatic trial credits. Only an authorized administrator can grant
-- calling time. This RPC can only inspect (or establish a zero-value wallet).
create or replace function public.wave_call_get_time()
returns bigint language plpgsql security definer set search_path=''
as $$
declare uid uuid := (select auth.uid()); current_balance bigint;
begin
 if uid is null or coalesce((select auth.jwt()->>'is_anonymous'),'false')='true'
 then raise exception 'Registered WAVE account required'; end if;
 insert into public.wave_call_time_wallets(user_id,remaining_seconds)
   values(uid,0) on conflict (user_id) do nothing;
 select remaining_seconds into current_balance from public.wave_call_time_wallets
   where user_id=uid;
 return current_balance;
end $$;

-- Caller chooses own speaking language and recipient listening language.
-- Only translation calls have the new minutes requirement.
create or replace function public.wave_call_start_translated(
 target_number text, source_language text, receiver_language text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare
 uid uuid := (select auth.uid());
 dest uuid;
 started uuid;
 seconds_remaining bigint;
begin
 if uid is null or coalesce((select auth.jwt()->>'is_anonymous'),'false')='true'
 then raise exception 'Registered WAVE account required'; end if;
 if target_number !~ '^[1-9][0-9]{11}$'
 then raise exception 'Enter a valid 12-digit WAVE number'; end if;
 if source_language not in ('ta','en','si') or
    receiver_language not in ('ta','en','si')
 then raise exception 'Unsupported call language'; end if;
 select user_id into dest from public.wave_call_numbers
   where wave_number=target_number;
 if dest is null or dest=uid
 then raise exception 'Number unavailable'; end if;
 insert into public.wave_call_time_wallets(user_id,remaining_seconds)
   values(uid,0) on conflict (user_id) do nothing;
 select remaining_seconds into seconds_remaining
   from public.wave_call_time_wallets where user_id=uid;
 if seconds_remaining < 1 then raise exception 'No WAVE Call minutes remaining'; end if;
 if (select count(*) from public.wave_call_sessions
     where caller_id=uid and created_at>now()-interval '1 minute')>=5
 then raise exception 'Too many call attempts; retry later'; end if;
 if exists (select 1 from public.wave_call_sessions
     where (caller_id=uid or callee_id=uid or caller_id=dest or callee_id=dest)
       and ((state='ringing' and expires_at>now()) or
            (state='accepted' and updated_at>now()-interval '4 hours')))
 then raise exception 'Caller or receiver busy'; end if;
 insert into public.wave_call_sessions
     (caller_id,callee_id,caller_language,callee_language,translated_mode)
 values(uid,dest,source_language,receiver_language,true)
 returning id into started;
 return started;
end $$;

-- Optional receiver preference before accepting; no third-party updates.
create or replace function public.wave_call_set_listening_language(
 call_uuid uuid, target_language text)
returns text language plpgsql security definer set search_path=''
as $$
declare uid uuid := (select auth.uid()); callee uuid; current_state text;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 if target_language not in ('ta','en','si')
 then raise exception 'Unsupported language'; end if;
 select callee_id,state into callee,current_state
 from public.wave_call_sessions where id=call_uuid for update;
 if not found or callee<>uid or current_state<>'ringing'
 then raise exception 'Call unavailable'; end if;
 update public.wave_call_sessions
 set callee_language=target_language where id=call_uuid;
 return target_language;
end $$;

-- Called once per elapsed second by the trusted FastAPI call gateway.
-- Replay of the same tick key does not charge the caller twice.
-- Never grant this function to a phone/client.
create or replace function public.wave_call_charge_second(
 p_call uuid, p_tick text)
returns jsonb language plpgsql security invoker set search_path=''
as $$
declare
 c public.wave_call_sessions%rowtype;
 balance bigint;
begin
 if length(p_tick) not between 1 and 80 then
   return pg_catalog.jsonb_build_object('charged',false,'reason','invalid_tick');
 end if;
 select * into c from public.wave_call_sessions
   where id=p_call for update;
 if not found or c.state<>'accepted' or c.translated_mode<>true or
    c.updated_at < now()-interval '4 hours' then
   return pg_catalog.jsonb_build_object('charged',false,'reason','inactive');
 end if;
 if exists (select 1 from public.wave_call_time_usage
            where call_id=p_call and tick_key=p_tick) then
   select remaining_seconds into balance from public.wave_call_time_wallets
     where user_id=c.caller_id;
   return pg_catalog.jsonb_build_object(
      'charged',true,'duplicate',true,'remaining_seconds',balance);
 end if;
 select remaining_seconds into balance from public.wave_call_time_wallets
   where user_id=c.caller_id for update;
 if balance is null or balance<=0 then
   return pg_catalog.jsonb_build_object('charged',false,'reason','no_minutes');
 end if;
 update public.wave_call_time_wallets
   set remaining_seconds=remaining_seconds-1,updated_at=now()
   where user_id=c.caller_id;
 insert into public.wave_call_time_usage(call_id,tick_key,caller_id)
   values (p_call,p_tick,c.caller_id);
 return pg_catalog.jsonb_build_object(
   'charged',true,'duplicate',false,'remaining_seconds',balance-1);
end $$;

revoke all on function public.wave_call_get_time() from public,anon,authenticated;
grant execute on function public.wave_call_get_time() to authenticated;
revoke all on function public.wave_call_start_translated(text,text,text)
  from public,anon,authenticated;
grant execute on function public.wave_call_start_translated(text,text,text)
  to authenticated;
revoke all on function public.wave_call_set_listening_language(uuid,text)
  from public,anon,authenticated;
grant execute on function public.wave_call_set_listening_language(uuid,text)
  to authenticated;
revoke all on function public.wave_call_charge_second(uuid,text)
  from public,anon,authenticated;
grant execute on function public.wave_call_charge_second(uuid,text)
  to service_role;


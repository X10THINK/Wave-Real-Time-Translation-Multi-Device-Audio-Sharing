-- Local-only Milestone 5 migration. Review and deploy separately after the
-- Flutter/gateway rollout is ready. No audio or provider credentials live here.

alter table public.translation_rooms
  add column if not exists source_language text not null default 'ta',
  add column if not exists max_participants integer not null default 20,
  add column if not exists access_policy text not null default 'invite_only',
  add column if not exists required_transport_capabilities text[] not null default '{}',
  add column if not exists ended_at timestamptz;

alter table public.translation_rooms
  drop constraint if exists translation_rooms_source_language_check,
  add constraint translation_rooms_source_language_check
    check (source_language ~ '^[a-z]{2,3}(-[A-Z]{2})?$'),
  drop constraint if exists translation_rooms_max_participants_check,
  add constraint translation_rooms_max_participants_check
    check (max_participants between 2 and 100),
  drop constraint if exists translation_rooms_access_policy_check,
  add constraint translation_rooms_access_policy_check
    check (access_policy in ('invite_only', 'approved_members'));

-- The original constraint allowed only one host and one receiver. Keep one
-- host through a partial unique index while allowing many receivers.
alter table public.room_memberships
  drop constraint if exists room_memberships_room_id_member_role_key;

create unique index if not exists room_memberships_one_host_per_room_idx
  on public.room_memberships (room_id)
  where member_role = 'host';

alter table public.room_memberships
  add column if not exists target_language text not null default 'en',
  add column if not exists connection_state text not null default 'connecting',
  add column if not exists last_seen_at timestamptz not null default now();

alter table public.room_memberships
  drop constraint if exists room_memberships_target_language_check,
  add constraint room_memberships_target_language_check check (
    target_language in (
      'en', 'hi', 'es', 'pt', 'fr', 'ja', 'ru', 'zh', 'de', 'ko',
      'id', 'vi', 'it', 'ta', 'si'
    )
  ),
  drop constraint if exists room_memberships_connection_state_check,
  add constraint room_memberships_connection_state_check check (
    connection_state in (
      'online_direct', 'online_relay', 'offline_peer', 'connecting',
      'reconnecting', 'disconnected'
    )
  );

create index if not exists room_memberships_room_language_idx
  on public.room_memberships (room_id, target_language)
  where member_role = 'receiver';

create table if not exists public.room_language_groups (
  room_id text not null references public.translation_rooms(room_id) on delete cascade,
  language_code text not null,
  active_member_count integer not null default 0 check (active_member_count >= 0),
  stream_state text not null default 'idle'
    check (stream_state in ('idle', 'starting', 'live', 'reconnecting', 'closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (room_id, language_code),
  check (language_code in (
    'en', 'hi', 'es', 'pt', 'fr', 'ja', 'ru', 'zh', 'de', 'ko',
    'id', 'vi', 'it', 'ta', 'si'
  ))
);

create table if not exists public.relay_sessions (
  id uuid primary key default gen_random_uuid(),
  room_id text not null references public.translation_rooms(room_id) on delete cascade,
  relay_user_id uuid not null references auth.users(id) on delete cascade,
  offline_user_id uuid not null references auth.users(id) on delete cascade,
  language_code text not null,
  status text not null default 'pending'
    check (status in ('pending', 'active', 'expired', 'closed')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '10 minutes'),
  closed_at timestamptz,
  check (relay_user_id <> offline_user_id),
  check (language_code in (
    'en', 'hi', 'es', 'pt', 'fr', 'ja', 'ru', 'zh', 'de', 'ko',
    'id', 'vi', 'it', 'ta', 'si'
  ))
);

create unique index if not exists relay_sessions_active_offline_user_idx
  on public.relay_sessions (room_id, offline_user_id)
  where status in ('pending', 'active');

alter table public.room_language_groups enable row level security;
alter table public.relay_sessions enable row level security;

create policy "members read room language groups"
  on public.room_language_groups for select to authenticated
  using (exists (
    select 1 from public.room_memberships membership
    where membership.room_id = room_language_groups.room_id
      and membership.user_id = (select auth.uid())
  ));

create policy "relay participants read relay sessions"
  on public.relay_sessions for select to authenticated
  using (
    relay_user_id = (select auth.uid())
    or offline_user_id = (select auth.uid())
    or exists (
      select 1 from public.translation_rooms room
      where room.room_id = relay_sessions.room_id
        and room.owner_user_id = (select auth.uid())
    )
  );

revoke all on public.room_language_groups from anon;
revoke all on public.relay_sessions from anon;
grant select on public.room_language_groups to authenticated;
grant select on public.relay_sessions to authenticated;

comment on table public.room_language_groups is
  'Ephemeral per-language room routing metadata; one provider pipeline per active target language.';
comment on table public.relay_sessions is
  'Short-lived authorization metadata for local peer relay; contains no audio or transcript payload.';

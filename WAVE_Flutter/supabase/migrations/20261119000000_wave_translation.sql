create table if not exists public.translation_rooms (
  room_id text primary key check (room_id ~ '^WAVE[0-9]{4}$'),
  owner_user_id uuid not null references auth.users(id) on delete cascade,
  proof_hash text not null check (length(proof_hash) = 64),
  status text not null default 'active' check (status in ('active', 'closed')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '45 minutes')
);

create table if not exists public.room_memberships (
  room_id text not null references public.translation_rooms(room_id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  member_role text not null check (member_role in ('host', 'receiver')),
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id),
  unique (room_id, member_role)
);

create table if not exists public.translation_sessions (
  id uuid primary key default gen_random_uuid(),
  room_id text not null references public.translation_rooms(room_id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  source_language text not null check (source_language in ('ta', 'en')),
  target_language text not null check (target_language in ('ta', 'en')),
  provider text not null default 'openai',
  status text not null default 'issued' check (status in ('issued', 'failed', 'closed')),
  issued_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '15 minutes')
);

create index if not exists translation_sessions_user_issued_idx
  on public.translation_sessions (user_id, issued_at desc);
create index if not exists translation_sessions_room_issued_idx
  on public.translation_sessions (room_id, issued_at desc);

alter table public.translation_rooms enable row level security;
alter table public.room_memberships enable row level security;
alter table public.translation_sessions enable row level security;

create policy "members read their rooms" on public.translation_rooms
  for select to authenticated
  using (exists (
    select 1 from public.room_memberships m
    where m.room_id = translation_rooms.room_id
      and m.user_id = (select auth.uid())
  ));
create policy "owners update their rooms" on public.translation_rooms
  for update to authenticated
  using (owner_user_id = (select auth.uid()))
  with check (owner_user_id = (select auth.uid()));

create policy "members read own membership"
  on public.room_memberships for select to authenticated
  using (user_id = (select auth.uid()));

create policy "users read own translation sessions"
  on public.translation_sessions for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.translation_rooms from anon;
revoke all on public.room_memberships from anon;
revoke all on public.translation_sessions from anon;
grant select, update on public.translation_rooms to authenticated;
grant select on public.room_memberships to authenticated;
grant select on public.translation_sessions to authenticated;

comment on table public.translation_rooms is
  'Minimal WAVE cloud authorization metadata; no audio or transcript content.';
comment on table public.translation_sessions is
  'Credential issuance audit metadata only; not authoritative OpenAI billing.';

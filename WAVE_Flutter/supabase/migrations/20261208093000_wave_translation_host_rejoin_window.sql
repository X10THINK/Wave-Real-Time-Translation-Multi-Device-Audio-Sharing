-- Durable Host-offline grace window for WAVE Live Translation rooms.
-- The Host can reconnect to the same room for 30 seconds after Leave for me.
alter table public.translation_rooms
  add column if not exists host_offline_until timestamptz;

create index if not exists translation_rooms_host_offline_until_idx
  on public.translation_rooms (host_offline_until)
  where host_offline_until is not null;

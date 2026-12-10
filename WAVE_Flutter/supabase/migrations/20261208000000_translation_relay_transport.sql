-- Pre-existing rooms continue using their direct cloud path.
alter table public.translation_rooms
  add column if not exists relay_transport text
  check (relay_transport in ('wifi', 'hotspot', 'bluetooth'));

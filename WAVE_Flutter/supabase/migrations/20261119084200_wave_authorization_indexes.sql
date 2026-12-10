create index if not exists translation_rooms_owner_user_idx
  on public.translation_rooms (owner_user_id);

create index if not exists room_memberships_user_idx
  on public.room_memberships (user_id);

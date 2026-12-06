-- Memory Booth (Together Mode) - Supabase Free Schema, RLS & Storage Policies
-- Run this entire script in Supabase Dashboard -> SQL Editor -> New query.

-- 1. Tables
create table if not exists public.rooms (
  code text primary key check (code ~ '^[A-Z0-9]{6}$'),
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  status text not null default 'active' check (status in ('active', 'closed'))
);

create table if not exists public.room_participants (
  id uuid primary key default gen_random_uuid(),
  room_code text not null references public.rooms(code) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  role text not null default 'guest' check (role in ('creator', 'guest')),
  connected boolean not null default true,
  joined_at timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  selected_photo_ids text[] not null default '{}',
  unique (room_code, user_id)
);

create table if not exists public.room_photos (
  id text primary key,
  room_code text not null references public.rooms(code) on delete cascade,
  uploader_uid uuid not null references auth.users(id) on delete cascade,
  uploader_name text not null,
  storage_path text not null,
  filter_name text not null default 'Original',
  capture_session_id text,
  created_at timestamptz not null default now()
);

-- Safe migration if room_photos already exists from an earlier setup.
alter table public.room_photos
  add column if not exists capture_session_id text;

create unique index if not exists uq_room_photos_session_uploader
  on public.room_photos (room_code, capture_session_id, uploader_uid)
  where capture_session_id is not null;

-- WebRTC signaling table (offer, answer, ICE candidates) scoped per active room.
create table if not exists public.room_signals (
  id uuid primary key default gen_random_uuid(),
  room_code text not null references public.rooms(code) on delete cascade,
  session_id text not null,
  sender_uid uuid not null references auth.users(id) on delete cascade,
  target_uid uuid not null references auth.users(id) on delete cascade,
  type text not null check (type in ('offer', 'answer', 'ice', 'bye')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_room_participants_room on public.room_participants (room_code, joined_at);
create index if not exists idx_room_photos_room on public.room_photos (room_code, created_at);
create index if not exists idx_room_signals_room on public.room_signals (room_code, created_at);

-- Full replica identity ensures Realtime delivers filtered UPDATE and DELETE events accurately.
alter table public.rooms replica identity full;
alter table public.room_participants replica identity full;
alter table public.room_photos replica identity full;
alter table public.room_signals replica identity full;

-- 2. Helper functions for RLS (SECURITY DEFINER avoids recursive policy evaluation)
create or replace function public.is_room_participant(p_code text)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.room_participants
    where room_code = p_code
      and user_id = auth.uid()
  );
$$;

create or replace function public.is_active_room(p_code text)
returns boolean
language sql
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.rooms
    where code = p_code
      and status = 'active'
      and expires_at > now()
  );
$$;

-- 3. Secure RPCs for room creation & code validation without exposing room lists
create or replace function public.create_together_room(p_code text, p_display_name text)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(trim(p_code));
  v_room public.rooms;
  v_name text := coalesce(nullif(trim(p_display_name), ''), 'Creator');
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;
  if v_code !~ '^[A-Z0-9]{6}$' then
    raise exception 'INVALID_ROOM_CODE';
  end if;

  -- Reclaim an expired/closed room code if one exists.
  delete from public.rooms
  where code = v_code and (expires_at <= now() or status = 'closed');

  insert into public.rooms (code, created_by, expires_at)
  values (v_code, v_uid, now() + interval '24 hours')
  returning * into v_room;

  insert into public.room_participants (room_code, user_id, name, role, connected, last_seen)
  values (v_room.code, v_uid, v_name, 'creator', true, now());

  return v_room;
end;
$$;

create or replace function public.join_together_room(p_code text, p_display_name text)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code text := upper(trim(p_code));
  v_room public.rooms;
  v_name text := coalesce(nullif(trim(p_display_name), ''), 'Partner');
begin
  if v_uid is null then
    raise exception 'Authentication required';
  end if;

  select * into v_room from public.rooms where code = v_code;
  if not found then
    raise exception 'ROOM_NOT_FOUND';
  end if;
  if v_room.status = 'closed' then
    raise exception 'ROOM_CLOSED';
  end if;
  if v_room.expires_at <= now() then
    raise exception 'ROOM_EXPIRED';
  end if;

  insert into public.room_participants (room_code, user_id, name, role, connected, last_seen)
  values (
    v_code,
    v_uid,
    v_name,
    case when v_room.created_by = v_uid then 'creator' else 'guest' end,
    true,
    now()
  )
  on conflict (room_code, user_id) do update
    set name = excluded.name,
        connected = true,
        last_seen = now();

  return v_room;
end;
$$;

revoke all on function public.create_together_room(text, text) from public;
grant execute on function public.create_together_room(text, text) to authenticated;

revoke all on function public.join_together_room(text, text) from public;
grant execute on function public.join_together_room(text, text) to authenticated;

grant execute on function public.is_room_participant(text) to authenticated;
grant execute on function public.is_active_room(text) to authenticated;

-- Explicit table grants required for PostgREST & Realtime (protected by RLS below)
grant usage on schema public to authenticated;
grant select, update, delete on public.rooms to authenticated;
grant select, update, delete on public.room_participants to authenticated;
grant select, insert, delete on public.room_photos to authenticated;
grant select, insert, delete on public.room_signals to authenticated;

-- 4. Enable Row Level Security
alter table public.rooms enable row level security;
alter table public.room_participants enable row level security;
alter table public.room_photos enable row level security;
alter table public.room_signals enable row level security;

drop policy if exists "Participants can read their room" on public.rooms;
create policy "Participants can read their room"
  on public.rooms for select to authenticated
  using (public.is_room_participant(code));

drop policy if exists "Creator can update or delete room" on public.rooms;
create policy "Creator can update or delete room"
  on public.rooms for all to authenticated
  using (created_by = auth.uid())
  with check (created_by = auth.uid());

drop policy if exists "Participants can view room members" on public.room_participants;
create policy "Participants can view room members"
  on public.room_participants for select to authenticated
  using (public.is_room_participant(room_code) and public.is_active_room(room_code));

drop policy if exists "Participants can update own status and picks" on public.room_participants;
create policy "Participants can update own status and picks"
  on public.room_participants for update to authenticated
  using (user_id = auth.uid() and public.is_active_room(room_code))
  with check (user_id = auth.uid());

drop policy if exists "Users or room creator can remove participants" on public.room_participants;
create policy "Users or room creator can remove participants"
  on public.room_participants for delete to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.rooms r
      where r.code = room_code and r.created_by = auth.uid()
    )
  );

drop policy if exists "Participants can view room photos" on public.room_photos;
create policy "Participants can view room photos"
  on public.room_photos for select to authenticated
  using (public.is_room_participant(room_code) and public.is_active_room(room_code));

drop policy if exists "Participants can insert own photos" on public.room_photos;
create policy "Participants can insert own photos"
  on public.room_photos for insert to authenticated
  with check (
    uploader_uid = auth.uid()
    and public.is_room_participant(room_code)
    and public.is_active_room(room_code)
  );

drop policy if exists "Uploader or creator can delete photos" on public.room_photos;
create policy "Uploader or creator can delete photos"
  on public.room_photos for delete to authenticated
  using (
    uploader_uid = auth.uid()
    or exists (
      select 1 from public.rooms r
      where r.code = room_code and r.created_by = auth.uid()
    )
  );

drop policy if exists "Participants can view signals addressed to them" on public.room_signals;
create policy "Participants can view signals addressed to them"
  on public.room_signals for select to authenticated
  using (
    (target_uid = auth.uid() or sender_uid = auth.uid())
    and public.is_room_participant(room_code)
    and public.is_active_room(room_code)
  );

drop policy if exists "Participants can send signals" on public.room_signals;
create policy "Participants can send signals"
  on public.room_signals for insert to authenticated
  with check (
    sender_uid = auth.uid()
    and public.is_room_participant(room_code)
    and public.is_active_room(room_code)
  );

drop policy if exists "Participants can clean up own signals" on public.room_signals;
create policy "Participants can clean up own signals"
  on public.room_signals for delete to authenticated
  using (
    sender_uid = auth.uid()
    or target_uid = auth.uid()
    or exists (
      select 1 from public.rooms r
      where r.code = room_code and r.created_by = auth.uid()
    )
  );

-- 5. Enable Realtime replication (safe if run once)
do $$
begin
  alter publication supabase_realtime add table public.rooms;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.room_participants;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.room_photos;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.room_signals;
exception when duplicate_object then null;
end $$;

-- 6. Private Storage bucket & RLS policies (10 MB max per image)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('room-photos', 'room-photos', false, 10485760, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "Room participants can read room photos" on storage.objects;
create policy "Room participants can read room photos"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'room-photos'
    and (storage.foldername(name))[1] = 'rooms'
    and public.is_room_participant((storage.foldername(name))[2])
    and public.is_active_room((storage.foldername(name))[2])
  );

drop policy if exists "Room participants can upload room photos" on storage.objects;
create policy "Room participants can upload room photos"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'room-photos'
    and owner = auth.uid()
    and (storage.foldername(name))[1] = 'rooms'
    and public.is_room_participant((storage.foldername(name))[2])
    and public.is_active_room((storage.foldername(name))[2])
  );

drop policy if exists "Owner or room creator can delete room photos" on storage.objects;
create policy "Owner or room creator can delete room photos"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'room-photos'
    and (
      owner = auth.uid()
      or exists (
        select 1 from public.rooms r
        where r.code = (storage.foldername(name))[2] and r.created_by = auth.uid()
      )
    )
  );

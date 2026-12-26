-- Run this script in the Supabase SQL Editor to set up:
-- 1. The public.spots table for verified bin / drop-off pins
-- 2. The public bin-photos storage bucket for compressed WebP photos
-- 3. Strict Row-Level Security (RLS) policies:
--    anyone can READ active pins and INSERT new valid pins,
--    but NO public client can UPDATE or DELETE existing data.

-- Enable pgcrypto for gen_random_uuid() if not already enabled
create extension if not exists pgcrypto;

-- 1. Spots table
create table if not exists public.spots (
  id uuid primary key default gen_random_uuid(),
  lat double precision not null check (lat >= -90 and lat <= 90),
  lng double precision not null check (lng >= -180 and lng <= 180),
  category text not null default 'general_bin',
  photo_url text,
  title text,
  accuracy double precision,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  last_verified_at timestamptz not null default now(),
  status text not null default 'ok' check (status in ('ok', 'overflowing', 'missing')),
  overflow_reports integer not null default 0 check (overflow_reports >= 0),
  missing_reports integer not null default 0 check (missing_reports >= 0)
);

-- Safe migrations if public.spots already existed
alter table public.spots
  add column if not exists last_verified_at timestamptz not null default now();

alter table public.spots
  add column if not exists status text not null default 'ok'
  check (status in ('ok', 'overflowing', 'missing'));

alter table public.spots
  add column if not exists overflow_reports integer not null default 0
  check (overflow_reports >= 0);

alter table public.spots
  add column if not exists missing_reports integer not null default 0
  check (missing_reports >= 0);

create index if not exists spots_active_created_at_idx
  on public.spots (is_active, created_at desc);

create index if not exists spots_active_lat_lng_idx
  on public.spots (is_active, lat, lng);

-- Enable Row-Level Security (RLS) on public.spots
alter table public.spots enable row level security;

-- Lock down table privileges: no public UPDATE or DELETE
revoke all on table public.spots from anon, authenticated;
grant select, insert on table public.spots to anon, authenticated;

-- Anyone can read active spots only
drop policy if exists "Public can view active spots" on public.spots;
create policy "Public can view active spots"
  on public.spots
  for select
  to anon, authenticated
  using (is_active = true);

-- Anyone can insert a new valid active pin (cannot insert pre-hidden or pre-flagged rows)
drop policy if exists "Public can insert verified spots" on public.spots;
drop policy if exists "Allow anon insert spots" on public.spots;
create policy "Public can insert verified spots"
  on public.spots
  for insert
  to anon, authenticated
  with check (
    is_active = true
    and status = 'ok'
    and overflow_reports = 0
    and missing_reports = 0
    and lat between -90 and 90
    and lng between -180 and 180
  );

-- Explicitly remove any broad UPDATE / DELETE policies on public.spots.
-- Status updates (Still Here / Overflowing / Missing auto-hide) run strictly
-- server-side through /api/spots/[id]/report using SUPABASE_SERVICE_ROLE_KEY.
drop policy if exists "Allow anon deactivate spots" on public.spots;
drop policy if exists "Public can update spots" on public.spots;
drop policy if exists "Public can delete spots" on public.spots;

-- 2. Public Storage bucket for verified WebP photos
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'bin-photos',
  'bin-photos',
  true,
  5242880, -- 5 MB
  array['image/webp', 'image/jpeg', 'image/png']
)
on conflict (id) do update
set
  public = true,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Public read access to photos in bin-photos
drop policy if exists "Public can view bin photos" on storage.objects;
create policy "Public can view bin photos"
  on storage.objects
  for select
  to anon, authenticated
  using (bucket_id = 'bin-photos');

-- Public insert access to upload new image files only (cannot overwrite or delete)
drop policy if exists "Public can upload bin photos" on storage.objects;
drop policy if exists "Allow anon upload bin photos" on storage.objects;
create policy "Public can upload bin photos"
  on storage.objects
  for insert
  to anon, authenticated
  with check (
    bucket_id = 'bin-photos'
    and lower(storage.extension(name)) in ('webp', 'jpg', 'jpeg', 'png')
  );

-- Explicitly remove any public UPDATE / DELETE policies on storage.objects
drop policy if exists "Public can update bin photos" on storage.objects;
drop policy if exists "Public can delete bin photos" on storage.objects;

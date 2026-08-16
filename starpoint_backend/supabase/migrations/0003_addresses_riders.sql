-- Customer addresses and rider profiles.
--
-- Locations are PostGIS geography points so distance work happens in the
-- database on a real spheroid, rather than in the client on approximate maths.

-- ---------------------------------------------------------------------------
-- Addresses
-- ---------------------------------------------------------------------------

create table public.addresses (
  id               uuid primary key default extensions.gen_random_uuid(),
  user_id          uuid not null references public.profiles (id) on delete cascade,
  label            text not null default 'Home',
  -- Ghana Post GPS code, which is how addresses are commonly given locally.
  digital_address  text,
  street           text not null default '',
  locality         text not null default '',
  region           text not null default '',
  landmark         text,
  location         extensions.geography(Point, 4326) not null,
  contact_name     text,
  contact_phone    text,
  is_default       boolean not null default false,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),

  constraint addresses_digital_address_format check (
    digital_address is null or digital_address ~ '^[A-Z]{2}-[0-9]{3,4}-[0-9]{4}$'
  ),
  constraint addresses_contact_phone_format check (
    contact_phone is null or contact_phone ~ '^\+233[0-9]{9}$'
  )
);

create index addresses_user_idx on public.addresses (user_id);
create index addresses_location_idx on public.addresses using gist (location);

-- At most one default per customer, enforced by the database rather than by
-- whichever client happened to write last.
create unique index addresses_one_default_per_user
  on public.addresses (user_id) where is_default;

create trigger addresses_set_updated_at
  before update on public.addresses
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Rider profiles
-- ---------------------------------------------------------------------------

create table public.rider_profiles (
  id                 uuid primary key references public.profiles (id) on delete cascade,
  status             public.rider_status not null default 'pending',
  vehicle_type       text not null default 'tricycle',
  vehicle_registration text,
  licence_number     text,
  id_document_path   text,
  licence_document_path text,
  is_online          boolean not null default false,
  last_location      extensions.geography(Point, 4326),
  last_seen_at       timestamptz,
  -- Denormalised from the ratings a customer leaves, maintained by trigger in
  -- 0004 so the rider list can sort without an aggregate on every query.
  rating_average     numeric(3, 2),
  rating_count       int not null default 0,
  completed_pickups  int not null default 0,
  -- Set by an admin when approving or rejecting.
  reviewed_by        uuid references public.profiles (id) on delete set null,
  reviewed_at        timestamptz,
  rejection_reason   text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),

  constraint rider_profiles_vehicle_type check (
    vehicle_type in ('motorcycle', 'tricycle', 'van', 'truck')
  ),
  constraint rider_profiles_rating_range check (
    rating_average is null or rating_average between 0 and 5
  )
);

-- Partial index over exactly the set the matcher scans: approved riders who are
-- online and have reported a position.
create index rider_profiles_available_idx
  on public.rider_profiles using gist (last_location)
  where status = 'approved' and is_online and last_location is not null;

create trigger rider_profiles_set_updated_at
  before update on public.rider_profiles
  for each row execute function public.set_updated_at();

-- A rider may not approve themselves, nor edit the fields that decide whether
-- they can work. Same reasoning as the profile privilege guard: with check
-- cannot compare against the previous row.
create or replace function public.guard_rider_verification()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.status is distinct from old.status
     or new.reviewed_by is distinct from old.reviewed_by
     or new.reviewed_at is distinct from old.reviewed_at
     or new.rating_average is distinct from old.rating_average
     or new.rating_count is distinct from old.rating_count
     or new.completed_pickups is distinct from old.completed_pickups
  then
    raise exception 'Only an administrator can change verification or performance fields'
      using errcode = '42501';
  end if;

  -- An unapproved rider must not be able to appear in the matcher.
  if new.is_online and old.status <> 'approved' then
    raise exception 'Rider is not approved to go online'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger rider_profiles_guard_verification
  before update on public.rider_profiles
  for each row execute function public.guard_rider_verification();

-- ---------------------------------------------------------------------------
-- Rider location history, used for the live tracking map
-- ---------------------------------------------------------------------------

create table public.rider_locations (
  id          bigint generated always as identity primary key,
  rider_id    uuid not null references public.rider_profiles (id) on delete cascade,
  location    extensions.geography(Point, 4326) not null,
  heading     numeric(5, 2),
  speed_mps   numeric(6, 2),
  accuracy_m  numeric(8, 2),
  recorded_at timestamptz not null default now(),

  constraint rider_locations_heading_range check (heading is null or heading between 0 and 360)
);

create index rider_locations_rider_time_idx
  on public.rider_locations (rider_id, recorded_at desc);

-- Keeps rider_profiles.last_location current without the app having to write
-- the same fact twice and risk the two disagreeing.
create or replace function public.sync_rider_last_location()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  update public.rider_profiles
     set last_location = new.location,
         last_seen_at  = new.recorded_at
   where id = new.rider_id;
  return new;
end;
$$;

create trigger rider_locations_sync_last
  after insert on public.rider_locations
  for each row execute function public.sync_rider_last_location();

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------

alter table public.addresses       enable row level security;
alter table public.rider_profiles  enable row level security;
alter table public.rider_locations enable row level security;

create policy addresses_owner_all on public.addresses
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy addresses_admin_read on public.addresses
  for select to authenticated
  using (public.is_admin());

-- A rider assigned to a pickup needs the address to get there. The join to
-- pickup_requests is added in 0004 once that table exists.

create policy rider_profiles_own on public.rider_profiles
  for select to authenticated
  using (id = (select auth.uid()) or public.is_admin());

create policy rider_profiles_insert_self on public.rider_profiles
  for insert to authenticated
  with check (id = (select auth.uid()));

create policy rider_profiles_update_self on public.rider_profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

create policy rider_profiles_admin_all on public.rider_profiles
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy rider_locations_insert_self on public.rider_locations
  for insert to authenticated
  with check (rider_id = (select auth.uid()));

create policy rider_locations_read_own on public.rider_locations
  for select to authenticated
  using (rider_id = (select auth.uid()) or public.is_admin());

-- Pickup requests: the heart of the service.
--
-- Two rules drive the whole design. Money is computed in the database, never
-- accepted from a client. And status moves only along legal edges, enforced by
-- a trigger, so no client and no future code path can skip a step.

create table public.pickup_requests (
  id              uuid primary key default extensions.gen_random_uuid(),
  -- Short human reference for support conversations, for example SPD-4F2A19.
  reference       text not null unique,
  user_id         uuid not null references public.profiles (id) on delete cascade,
  rider_id        uuid references public.rider_profiles (id) on delete set null,
  address_id      uuid not null references public.addresses (id) on delete restrict,
  waste_type_id   uuid not null references public.waste_types (id) on delete restrict,
  bin_size_id     uuid not null references public.bin_sizes (id) on delete restrict,

  status          public.pickup_status not null default 'pending',
  scheduled_for   timestamptz not null,
  notes           text,
  photo_paths     text[] not null default '{}',

  -- Copied at creation so the location the rider navigates to cannot shift
  -- underneath an in flight job if the customer edits their address book.
  location        extensions.geography(Point, 4326) not null,

  -- Priced by the database. See quote_pickup in 0007.
  base_price      numeric(10, 2) not null,
  addons_price    numeric(10, 2) not null default 0,
  discount        numeric(10, 2) not null default 0,
  total_price     numeric(10, 2) generated always as
                    (base_price + addons_price - discount) stored,
  payment_method  public.payment_method not null,

  claimed_at      timestamptz,
  completed_at    timestamptz,
  cancelled_at    timestamptz,
  cancellation_reason text,

  rating          int,
  rating_comment  text,

  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),

  constraint pickup_requests_prices_non_negative
    check (base_price >= 0 and addons_price >= 0 and discount >= 0),
  constraint pickup_requests_discount_within_total
    check (discount <= base_price + addons_price),
  constraint pickup_requests_rating_range
    check (rating is null or rating between 1 and 5),
  -- A job past the claim stage must have a rider attached.
  constraint pickup_requests_rider_required_when_active
    check (status not in ('claimed', 'en_route', 'arrived', 'collecting', 'completed')
           or rider_id is not null)
);

create index pickup_requests_user_idx   on public.pickup_requests (user_id, created_at desc);
create index pickup_requests_rider_idx  on public.pickup_requests (rider_id, created_at desc);
create index pickup_requests_status_idx on public.pickup_requests (status, scheduled_for);
create index pickup_requests_location_idx on public.pickup_requests using gist (location);

-- The matcher only ever scans unclaimed jobs, so index exactly that set.
create index pickup_requests_open_idx
  on public.pickup_requests using gist (location)
  where status = 'pending' and rider_id is null;

create trigger pickup_requests_set_updated_at
  before update on public.pickup_requests
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Add ons chosen for a pickup
-- ---------------------------------------------------------------------------

create table public.pickup_addons (
  pickup_id  uuid not null references public.pickup_requests (id) on delete cascade,
  addon_id   uuid not null references public.service_addons (id) on delete restrict,
  -- Price captured at booking, so a later price change cannot rewrite history.
  price      numeric(10, 2) not null,
  primary key (pickup_id, addon_id),

  constraint pickup_addons_price_non_negative check (price >= 0)
);

-- ---------------------------------------------------------------------------
-- Immutable audit trail of every status change
-- ---------------------------------------------------------------------------

create table public.pickup_status_events (
  id          bigint generated always as identity primary key,
  pickup_id   uuid not null references public.pickup_requests (id) on delete cascade,
  from_status public.pickup_status,
  to_status   public.pickup_status not null,
  actor_id    uuid references public.profiles (id) on delete set null,
  note        text,
  created_at  timestamptz not null default now()
);

create index pickup_status_events_pickup_idx
  on public.pickup_status_events (pickup_id, created_at);

-- ---------------------------------------------------------------------------
-- Reference generation
-- ---------------------------------------------------------------------------

create or replace function public.generate_pickup_reference()
returns trigger
language plpgsql
as $$
begin
  if new.reference is null or new.reference = '' then
    -- Six hex characters from a random uuid. Collisions are caught by the
    -- unique constraint and retried by the caller rather than looped over here.
    new.reference := 'SPD-' || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 6));
  end if;
  return new;
end;
$$;

create trigger pickup_requests_generate_reference
  before insert on public.pickup_requests
  for each row execute function public.generate_pickup_reference();

-- ---------------------------------------------------------------------------
-- Status machine
-- ---------------------------------------------------------------------------

create or replace function public.pickup_status_allowed(
  from_status public.pickup_status,
  to_status   public.pickup_status
)
returns boolean
language sql
immutable
as $$
  select case from_status
    when 'pending'    then to_status in ('claimed', 'cancelled')
    when 'claimed'    then to_status in ('en_route', 'cancelled', 'failed', 'pending')
    when 'en_route'   then to_status in ('arrived', 'cancelled', 'failed')
    when 'arrived'    then to_status in ('collecting', 'failed')
    when 'collecting' then to_status in ('completed', 'failed')
    -- Terminal.
    else false
  end;
$$;

comment on function public.pickup_status_allowed is
  'Legal status edges. claimed can return to pending when a rider releases a job.';

create or replace function public.enforce_pickup_transition()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.status is distinct from old.status then
    if not public.pickup_status_allowed(old.status, new.status) then
      raise exception 'Cannot move a pickup from % to %', old.status, new.status
        using errcode = '23514';
    end if;

    -- Timestamps belong to the transition, not to whatever the client sends.
    if new.status = 'claimed' then
      new.claimed_at := coalesce(new.claimed_at, now());
    elsif new.status = 'completed' then
      new.completed_at := now();
    elsif new.status in ('cancelled', 'failed') then
      new.cancelled_at := now();
    elsif new.status = 'pending' then
      -- Released back to the pool: clear the rider so it is claimable again.
      new.rider_id := null;
      new.claimed_at := null;
    end if;

    insert into public.pickup_status_events (pickup_id, from_status, to_status, actor_id)
    values (new.id, old.status, new.status, (select auth.uid()));
  end if;

  return new;
end;
$$;

create trigger pickup_requests_enforce_transition
  before update on public.pickup_requests
  for each row execute function public.enforce_pickup_transition();

-- Records the opening state so the audit trail has no gap at the start.
create or replace function public.record_pickup_created()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.pickup_status_events (pickup_id, from_status, to_status, actor_id)
  values (new.id, null, new.status, (select auth.uid()));
  return new;
end;
$$;

create trigger pickup_requests_record_created
  after insert on public.pickup_requests
  for each row execute function public.record_pickup_created();

-- ---------------------------------------------------------------------------
-- Pricing and field immutability
--
-- A customer may edit an unclaimed request, but must never be able to edit what
-- it costs, who is assigned, or how far along it is.
-- ---------------------------------------------------------------------------

create or replace function public.guard_pickup_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.base_price is distinct from old.base_price
     or new.addons_price is distinct from old.addons_price
     or new.discount is distinct from old.discount
     or new.reference is distinct from old.reference
     or new.user_id is distinct from old.user_id
  then
    raise exception 'Pricing and ownership are set by the system'
      using errcode = '42501';
  end if;

  -- The customer may not assign a rider; a rider claims through claim_pickup.
  if new.rider_id is distinct from old.rider_id
     and (select auth.uid()) = old.user_id
  then
    raise exception 'A customer cannot assign a rider'
      using errcode = '42501';
  end if;

  -- Editing the substance of a job is only fair before someone has taken it on.
  if old.status <> 'pending'
     and (new.waste_type_id is distinct from old.waste_type_id
          or new.bin_size_id is distinct from old.bin_size_id
          or new.address_id is distinct from old.address_id
          or new.scheduled_for is distinct from old.scheduled_for)
  then
    raise exception 'A pickup can only be edited while it is still pending'
      using errcode = '23514';
  end if;

  -- Only the customer rates, and only once the work is done.
  if new.rating is distinct from old.rating then
    if (select auth.uid()) <> old.user_id then
      raise exception 'Only the customer can rate a pickup' using errcode = '42501';
    end if;
    if old.status <> 'completed' then
      raise exception 'A pickup can only be rated once completed' using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

create trigger pickup_requests_guard_fields
  before update on public.pickup_requests
  for each row execute function public.guard_pickup_fields();

-- ---------------------------------------------------------------------------
-- Rider rating rollup
-- ---------------------------------------------------------------------------

create or replace function public.sync_rider_rating()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.rating is null or new.rating is not distinct from old.rating or new.rider_id is null then
    return new;
  end if;

  update public.rider_profiles r
     set rating_average = stats.avg_rating,
         rating_count   = stats.total
    from (
      select round(avg(rating)::numeric, 2) as avg_rating, count(*) as total
        from public.pickup_requests
       where rider_id = new.rider_id and rating is not null
    ) as stats
   where r.id = new.rider_id;

  return new;
end;
$$;

create trigger pickup_requests_sync_rider_rating
  after update of rating on public.pickup_requests
  for each row execute function public.sync_rider_rating();

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------

alter table public.pickup_requests      enable row level security;
alter table public.pickup_addons        enable row level security;
alter table public.pickup_status_events enable row level security;

-- Customers see their own. Riders see the job they hold, plus the open pool so
-- they have something to claim. Admins see everything.
create policy pickup_requests_select on public.pickup_requests
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or rider_id = (select auth.uid())
    or (status = 'pending' and rider_id is null and public.is_rider())
    or public.is_admin()
  );

create policy pickup_requests_insert_own on public.pickup_requests
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy pickup_requests_update_participants on public.pickup_requests
  for update to authenticated
  using (
    user_id = (select auth.uid())
    or rider_id = (select auth.uid())
    or (status = 'pending' and rider_id is null and public.is_rider())
    or public.is_admin()
  )
  with check (
    user_id = (select auth.uid())
    or rider_id = (select auth.uid())
    or public.is_admin()
  );

-- Deleting would destroy the audit trail. Customers cancel instead, which is a
-- status change and stays on the record.
create policy pickup_requests_admin_delete on public.pickup_requests
  for delete to authenticated
  using (public.is_admin());

create policy pickup_addons_select on public.pickup_addons
  for select to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
    )
    or public.is_admin()
  );

create policy pickup_addons_insert_owner on public.pickup_addons
  for insert to authenticated
  with check (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id and p.user_id = (select auth.uid()) and p.status = 'pending'
    )
  );

create policy pickup_addons_admin_all on public.pickup_addons
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- The trail is readable by the people involved and writable by nobody: rows
-- arrive only through the transition trigger, which runs as definer.
create policy pickup_status_events_select on public.pickup_status_events
  for select to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
    )
    or public.is_admin()
  );

-- Now that pickup_requests exists, let an assigned rider read the address they
-- have been sent to.
create policy addresses_assigned_rider_read on public.addresses
  for select to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.address_id = addresses.id
         and p.rider_id = (select auth.uid())
         and p.status in ('claimed', 'en_route', 'arrived', 'collecting')
    )
  );

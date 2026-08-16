-- Live navigation, routing and ETA.
--
-- This is the layer that makes tracking feel like Bolt or Yango rather than a
-- dot on a map. Three ideas carry it:
--
--   1. A route is computed once per leg and cached, not re-requested on every
--      GPS tick. OSRM is a free public service and hammering it is both rude
--      and slow.
--   2. Progress along that route is a number the database owns, so the customer
--      screen and the rider screen cannot disagree about how far away the rider
--      is.
--   3. ETA is smoothed against observed speed rather than trusting the original
--      routing estimate for the whole trip, which is what stops the countdown
--      jumping around.

-- ---------------------------------------------------------------------------
-- Cached routes
-- ---------------------------------------------------------------------------

create type public.route_leg as enum (
  'to_pickup',   -- rider heading to the customer
  'to_disposal'  -- loaded, heading to the disposal site
);

create table public.pickup_routes (
  id            uuid primary key default extensions.gen_random_uuid(),
  pickup_id     uuid not null references public.pickup_requests (id) on delete cascade,
  rider_id      uuid not null references public.rider_profiles (id) on delete cascade,
  leg           public.route_leg not null default 'to_pickup',

  origin        extensions.geography(Point, 4326) not null,
  destination   extensions.geography(Point, 4326) not null,

  -- Encoded polyline exactly as OSRM returned it, so the app decodes the same
  -- geometry the ETA was computed from.
  geometry      text not null,
  geometry_precision int not null default 6,
  distance_m    numeric(10, 1) not null,
  duration_s    int not null,
  -- Turn by turn manoeuvres, ready to read out one at a time.
  steps         jsonb not null default '[]'::jsonb,

  computed_at   timestamptz not null default now(),
  -- Superseded routes are kept for one job so a reroute can be audited.
  is_current    boolean not null default true,

  constraint pickup_routes_distance_non_negative check (distance_m >= 0),
  constraint pickup_routes_duration_non_negative check (duration_s >= 0)
);

create index pickup_routes_pickup_idx on public.pickup_routes (pickup_id, computed_at desc);

-- Exactly one live route per leg of a job.
create unique index pickup_routes_one_current_per_leg
  on public.pickup_routes (pickup_id, leg) where is_current;

-- ---------------------------------------------------------------------------
-- Live trip state
--
-- One row per active job, updated as the rider moves. This is what the customer
-- app subscribes to over Realtime, so it deliberately holds everything the
-- tracking screen needs and nothing it does not.
-- ---------------------------------------------------------------------------

create table public.trip_progress (
  pickup_id        uuid primary key references public.pickup_requests (id) on delete cascade,
  rider_id         uuid not null references public.rider_profiles (id) on delete cascade,
  route_id         uuid references public.pickup_routes (id) on delete set null,

  location         extensions.geography(Point, 4326) not null,
  heading          numeric(5, 2),
  speed_mps        numeric(6, 2),

  -- How far along the cached route the rider has travelled, and what is left.
  distance_covered_m  numeric(10, 1) not null default 0,
  distance_remaining_m numeric(10, 1) not null default 0,
  duration_remaining_s int not null default 0,

  -- Index into pickup_routes.steps, so the app knows which instruction is live
  -- without re-deriving it from coordinates.
  current_step_index int not null default 0,

  eta              timestamptz,
  -- Rolling average speed in metres per second, used to smooth the ETA.
  observed_speed_mps numeric(6, 2),
  is_off_route     boolean not null default false,
  reroute_count    int not null default 0,

  updated_at       timestamptz not null default now(),

  constraint trip_progress_distances_non_negative
    check (distance_covered_m >= 0 and distance_remaining_m >= 0),
  constraint trip_progress_step_non_negative check (current_step_index >= 0)
);

create index trip_progress_rider_idx on public.trip_progress (rider_id);

create trigger trip_progress_set_updated_at
  before update on public.trip_progress
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Distance and ETA helpers
-- ---------------------------------------------------------------------------

create or replace function public.haversine_m(
  a extensions.geography(Point, 4326),
  b extensions.geography(Point, 4326)
)
returns double precision
language sql
immutable
parallel safe
as $$
  select extensions.ST_Distance(a, b);
$$;

comment on function public.haversine_m is
  'Spheroidal distance in metres. PostGIS geography already does the right thing here.';

/*
 * Straight line ETA, used before a road route exists.
 *
 * A crow-flies distance underestimates real driving by a predictable factor in
 * dense city grids. Accra sits around 1.35, which is what the default reflects.
 * Once OSRM returns a real route, that replaces this entirely.
 */
create or replace function public.estimate_duration_s(
  p_distance_m   double precision,
  p_speed_kph    numeric default null,
  p_detour_factor numeric default null
)
returns int
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_speed  numeric;
  v_detour numeric;
begin
  select coalesce(p_speed_kph, (value ->> 'value')::numeric, 22)
    into v_speed
    from public.app_settings where key = 'average_speed_kph';
  v_speed := coalesce(v_speed, coalesce(p_speed_kph, 22));

  select coalesce(p_detour_factor, (value ->> 'value')::numeric, 1.35)
    into v_detour
    from public.app_settings where key = 'route_detour_factor';
  v_detour := coalesce(v_detour, coalesce(p_detour_factor, 1.35));

  if v_speed <= 0 then
    v_speed := 22;
  end if;

  -- metres -> km -> hours -> seconds
  return greatest(60, round((p_distance_m * v_detour / 1000.0) / v_speed * 3600.0)::int);
end;
$$;

grant execute on function public.estimate_duration_s(double precision, numeric, numeric) to authenticated;

-- ---------------------------------------------------------------------------
-- Storing a computed route
--
-- The app calls OSRM (free, open source) and hands the result here. Routing
-- itself stays outside the database because Postgres has no business making
-- outbound HTTP calls on a user's request path.
-- ---------------------------------------------------------------------------

create or replace function public.save_pickup_route(
  p_pickup_id  uuid,
  p_geometry   text,
  p_distance_m numeric,
  p_duration_s int,
  p_steps      jsonb default '[]'::jsonb,
  p_leg        public.route_leg default 'to_pickup',
  p_origin_lat double precision default null,
  p_origin_lng double precision default null
)
returns public.pickup_routes
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider  uuid := (select auth.uid());
  v_pickup public.pickup_requests;
  v_origin extensions.geography(Point, 4326);
  v_route  public.pickup_routes;
begin
  select * into v_pickup from public.pickup_requests where id = p_pickup_id;
  if not found then
    raise exception 'That job no longer exists' using errcode = 'P0002';
  end if;
  if v_pickup.rider_id is distinct from v_rider then
    raise exception 'That job is not assigned to you' using errcode = '42501';
  end if;

  v_origin := case
    when p_origin_lat is not null and p_origin_lng is not null
      then extensions.ST_SetSRID(extensions.ST_MakePoint(p_origin_lng, p_origin_lat), 4326)::extensions.geography
    else (select last_location from public.rider_profiles where id = v_rider)
  end;

  if v_origin is null then
    raise exception 'No rider position available to route from' using errcode = '23514';
  end if;

  -- Retire the previous route for this leg before inserting the new one, so the
  -- one-current-per-leg index is never violated mid statement.
  update public.pickup_routes
     set is_current = false
   where pickup_id = p_pickup_id and leg = p_leg and is_current;

  insert into public.pickup_routes (
    pickup_id, rider_id, leg, origin, destination,
    geometry, distance_m, duration_s, steps
  )
  values (
    p_pickup_id, v_rider, p_leg, v_origin, v_pickup.location,
    p_geometry, p_distance_m, p_duration_s, coalesce(p_steps, '[]'::jsonb)
  )
  returning * into v_route;

  -- Seed trip progress so the customer sees an ETA immediately rather than
  -- waiting for the first location ping.
  insert into public.trip_progress (
    pickup_id, rider_id, route_id, location,
    distance_remaining_m, duration_remaining_s, eta
  )
  values (
    p_pickup_id, v_rider, v_route.id, v_origin,
    p_distance_m, p_duration_s, now() + make_interval(secs => p_duration_s)
  )
  on conflict (pickup_id) do update
    set route_id = excluded.route_id,
        distance_remaining_m = excluded.distance_remaining_m,
        duration_remaining_s = excluded.duration_remaining_s,
        eta = excluded.eta,
        current_step_index = 0,
        distance_covered_m = 0,
        is_off_route = false,
        reroute_count = public.trip_progress.reroute_count + 1;

  return v_route;
end;
$$;

grant execute on function public.save_pickup_route(
  uuid, text, numeric, int, jsonb, public.route_leg, double precision, double precision
) to authenticated;

-- ---------------------------------------------------------------------------
-- The heartbeat
--
-- Called by the rider app every few seconds while a job is live. It records the
-- position, updates progress, and recomputes the ETA in one round trip, so the
-- app makes one call rather than four.
-- ---------------------------------------------------------------------------

create or replace function public.push_rider_position(
  p_lat        double precision,
  p_lng        double precision,
  p_heading    numeric default null,
  p_speed_mps  numeric default null,
  p_accuracy_m numeric default null,
  p_pickup_id  uuid default null,
  -- The app knows where it is along the decoded polyline; the database does not
  -- need to redo that geometry work.
  p_distance_remaining_m numeric default null,
  p_step_index int default null,
  p_is_off_route boolean default false
)
returns public.trip_progress
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider    uuid := (select auth.uid());
  v_point    extensions.geography(Point, 4326);
  v_progress public.trip_progress;
  v_route    public.pickup_routes;
  v_remaining numeric;
  v_duration int;
  v_speed    numeric;
begin
  if not exists (select 1 from public.rider_profiles where id = v_rider) then
    raise exception 'Riders only' using errcode = '42501';
  end if;

  v_point := extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography;

  insert into public.rider_locations (rider_id, location, heading, speed_mps, accuracy_m)
  values (v_rider, v_point, p_heading, p_speed_mps, p_accuracy_m);

  if p_pickup_id is null then
    return null;
  end if;

  select * into v_progress from public.trip_progress where pickup_id = p_pickup_id for update;
  if not found then
    return null;
  end if;
  if v_progress.rider_id is distinct from v_rider then
    raise exception 'That job is not assigned to you' using errcode = '42501';
  end if;

  select * into v_route from public.pickup_routes where id = v_progress.route_id;

  -- Prefer what the app measured against the real polyline. Fall back to a
  -- straight line to the destination when it did not supply one.
  v_remaining := coalesce(
    p_distance_remaining_m,
    extensions.ST_Distance(v_point, coalesce(v_route.destination, v_point))
  );

  -- Smooth the observed speed so one stop at a junction does not throw the ETA.
  -- An exponential moving average with a heavy weight on history is enough, and
  -- avoids keeping a window of samples around.
  v_speed := case
    when p_speed_mps is null or p_speed_mps < 0.5 then v_progress.observed_speed_mps
    when v_progress.observed_speed_mps is null then p_speed_mps
    else round(v_progress.observed_speed_mps * 0.7 + p_speed_mps * 0.3, 2)
  end;

  -- With a usable observed speed, trust it. Otherwise fall back to the routing
  -- estimate scaled by how much of the route is left.
  if v_speed is not null and v_speed >= 1.0 then
    v_duration := greatest(30, round(v_remaining / v_speed)::int);
  elsif v_route.distance_m is not null and v_route.distance_m > 0 then
    v_duration := greatest(30, round(v_route.duration_s * (v_remaining / v_route.distance_m))::int);
  else
    v_duration := public.estimate_duration_s(v_remaining::double precision);
  end if;

  update public.trip_progress
     set location = v_point,
         heading  = coalesce(p_heading, heading),
         speed_mps = p_speed_mps,
         observed_speed_mps = v_speed,
         distance_remaining_m = v_remaining,
         distance_covered_m = greatest(0, coalesce(v_route.distance_m, 0) - v_remaining),
         duration_remaining_s = v_duration,
         current_step_index = coalesce(p_step_index, current_step_index),
         is_off_route = p_is_off_route,
         eta = now() + make_interval(secs => v_duration)
   where pickup_id = p_pickup_id
  returning * into v_progress;

  return v_progress;
end;
$$;

grant execute on function public.push_rider_position(
  double precision, double precision, numeric, numeric, numeric, uuid, numeric, int, boolean
) to authenticated;

-- ---------------------------------------------------------------------------
-- What the customer's tracking screen reads
-- ---------------------------------------------------------------------------

create or replace function public.pickup_tracking(p_pickup_id uuid)
returns table (
  pickup_id        uuid,
  status           public.pickup_status,
  rider_name       text,
  rider_phone      text,
  rider_rating     numeric,
  vehicle_type     text,
  rider_lat        double precision,
  rider_lng        double precision,
  heading          numeric,
  distance_remaining_m numeric,
  duration_remaining_s int,
  eta              timestamptz,
  route_geometry   text,
  current_instruction text
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := (select auth.uid());
begin
  if not exists (
    select 1 from public.pickup_requests p
     where p.id = p_pickup_id
       and (p.user_id = v_user or p.rider_id = v_user or public.is_admin())
  ) then
    raise exception 'That is not your pickup' using errcode = '42501';
  end if;

  return query
    select p.id,
           p.status,
           pr.full_name,
           -- The rider's number is only useful, and only appropriate, while
           -- they are actually on their way.
           case when p.status in ('claimed', 'en_route', 'arrived', 'collecting')
                then pr.phone else null end,
           rp.rating_average,
           rp.vehicle_type,
           extensions.ST_Y(tp.location::extensions.geometry),
           extensions.ST_X(tp.location::extensions.geometry),
           tp.heading,
           tp.distance_remaining_m,
           tp.duration_remaining_s,
           tp.eta,
           rt.geometry,
           rt.steps -> tp.current_step_index ->> 'instruction'
      from public.pickup_requests p
      left join public.trip_progress tp on tp.pickup_id = p.id
      left join public.pickup_routes rt on rt.id = tp.route_id
      left join public.rider_profiles rp on rp.id = p.rider_id
      left join public.profiles pr on pr.id = p.rider_id
     where p.id = p_pickup_id;
end;
$$;

grant execute on function public.pickup_tracking(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Rider performance, backing the "performance" screen in the rider app
-- ---------------------------------------------------------------------------

create or replace function public.rider_performance(p_days int default 30)
returns table (
  completed_pickups  bigint,
  cancelled_pickups  bigint,
  acceptance_rate    numeric,
  total_distance_m   numeric,
  gross_earnings     numeric,
  net_earnings       numeric,
  rating_average     numeric,
  rating_count       int
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider uuid := (select auth.uid());
  v_since timestamptz := now() - make_interval(days => greatest(p_days, 1));
begin
  return query
    select
      count(*) filter (where p.status = 'completed'),
      count(*) filter (where p.status in ('cancelled', 'failed')),
      case when count(*) = 0 then null
           else round(100.0 * count(*) filter (where p.status = 'completed') / count(*), 1)
      end,
      coalesce(sum(r.distance_m) filter (where p.status = 'completed'), 0),
      coalesce(sum(e.gross), 0),
      coalesce(sum(e.net), 0),
      rp.rating_average,
      rp.rating_count
    from public.rider_profiles rp
    left join public.pickup_requests p
      on p.rider_id = rp.id and p.created_at >= v_since
    left join public.rider_earnings e on e.pickup_id = p.id
    left join public.pickup_routes r on r.pickup_id = p.id and r.is_current
   where rp.id = v_rider
   group by rp.rating_average, rp.rating_count;
end;
$$;

grant execute on function public.rider_performance(int) to authenticated;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------

alter table public.pickup_routes  enable row level security;
alter table public.trip_progress  enable row level security;

-- Written only through save_pickup_route and push_rider_position, both definer.
create policy pickup_routes_participants_read on public.pickup_routes
  for select to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
    )
    or public.is_admin()
  );

create policy trip_progress_participants_read on public.trip_progress
  for select to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
    )
    or public.is_admin()
  );

-- Realtime needs these in the publication for the tracking screen to stream.
alter publication supabase_realtime add table public.trip_progress;
alter publication supabase_realtime add table public.pickup_requests;
alter publication supabase_realtime add table public.notifications;
alter publication supabase_realtime add table public.messages;

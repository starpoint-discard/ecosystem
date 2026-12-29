-- Where the work is, not just how far away.
--
-- `nearby_pickups` returned a distance and nothing else positional, so the
-- rider app could tell somebody a job was 10.8km away and could not show them
-- which direction that was in. A list of distances is not how anybody decides
-- which job to take: a rider wants to see that three of them are along the
-- road they are already on.
--
-- The same gap applied to the offer notification, which carried a distance for
-- a job it could not put on a map.
--
-- Adding columns to a function's return type needs a drop, since `create or
-- replace` cannot change it. Nothing else in the system calls this.

drop function if exists public.nearby_pickups(int, int);

create function public.nearby_pickups(
  p_radius_metres int default 15000,
  p_limit         int default 50
)
returns table (
  id            uuid,
  reference     text,
  status        public.pickup_status,
  scheduled_for timestamptz,
  total_price   numeric,
  waste_type    text,
  bin_size      text,
  locality      text,
  distance_m    double precision,
  -- New. Plain degrees rather than the geography, because every client would
  -- otherwise have to decode EWKB to draw a pin, and one of them already got
  -- that wrong for months.
  lat           double precision,
  lng           double precision
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider    uuid := (select auth.uid());
  v_location extensions.geography(Point, 4326);
begin
  select r.last_location into v_location
    from public.rider_profiles r
   where r.id = v_rider and r.status = 'approved' and r.is_online;

  if v_location is null then
    -- Not approved, not online, or no position reported yet. An empty result
    -- is the honest answer rather than an error the rider cannot act on.
    return;
  end if;

  return query
    select p.id,
           p.reference,
           p.status,
           p.scheduled_for,
           p.total_price,
           w.name,
           b.name,
           a.locality,
           extensions.ST_Distance(p.location, v_location) as distance_m,
           extensions.ST_Y(p.location::extensions.geometry),
           extensions.ST_X(p.location::extensions.geometry)
      from public.pickup_requests p
      join public.waste_types w on w.id = p.waste_type_id
      join public.bin_sizes  b on b.id = p.bin_size_id
      join public.addresses  a on a.id = p.address_id
     where p.status = 'pending'
       and p.rider_id is null
       and extensions.ST_DWithin(p.location, v_location, p_radius_metres)
     order by distance_m
     limit least(p_limit, 100);
end;
$$;

comment on function public.nearby_pickups is
  'Open jobs near the calling rider, nearest first, with coordinates so they can be drawn. Uses the partial GiST index on open pickups.';

grant execute on function public.nearby_pickups(int, int) to authenticated;

-- ---------------------------------------------------------------------------
-- The offer carries them too
-- ---------------------------------------------------------------------------

create or replace function public.offer_pickup_to_riders(p_pickup_id uuid)
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pickup  public.pickup_requests;
  v_radius  int;
  v_waste   text;
  v_bin     text;
  v_place   text;
  v_offered int := 0;
begin
  select * into v_pickup from public.pickup_requests where id = p_pickup_id;

  if v_pickup.id is null
     or v_pickup.status <> 'pending'
     or v_pickup.rider_id is not null
     or v_pickup.location is null
  then
    return 0;
  end if;

  select coalesce((value ->> 'value')::int, 15000)
    into v_radius
    from public.app_settings
   where key = 'search_radius_metres';
  v_radius := coalesce(v_radius, 15000);

  select w.name, b.name, a.locality
    into v_waste, v_bin, v_place
    from public.waste_types w,
         public.bin_sizes b,
         public.addresses a
   where w.id = v_pickup.waste_type_id
     and b.id = v_pickup.bin_size_id
     and a.id = v_pickup.address_id;

  with matched as (
    select r.id,
           extensions.ST_Distance(v_pickup.location, r.last_location) as distance_m
      from public.rider_profiles r
     where r.status = 'approved'
       and r.is_online
       and r.last_location is not null
       and extensions.ST_DWithin(v_pickup.location, r.last_location, v_radius)
  )
  insert into public.notifications (user_id, title, body, category, data)
  select m.id,
         'New pickup nearby',
         coalesce(v_waste, 'Pickup') || ' in ' || coalesce(v_place, 'your area')
           || ', GHS ' || to_char(v_pickup.total_price, 'FM999990.00'),
         'job_offer',
         jsonb_build_object(
           'pickup_id', v_pickup.id,
           'reference', v_pickup.reference,
           'waste_type', coalesce(v_waste, ''),
           'bin_size', coalesce(v_bin, ''),
           'locality', coalesce(v_place, ''),
           'total_price', v_pickup.total_price,
           'scheduled_for', v_pickup.scheduled_for,
           'distance_m', round(m.distance_m),
           'lat', extensions.ST_Y(v_pickup.location::extensions.geometry),
           'lng', extensions.ST_X(v_pickup.location::extensions.geometry)
         )
    from matched m
  on conflict do nothing;

  get diagnostics v_offered = row_count;
  return v_offered;
end;
$$;

revoke all on function public.offer_pickup_to_riders(uuid) from public;

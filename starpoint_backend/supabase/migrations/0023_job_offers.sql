-- Telling riders a job exists.
--
-- Until now nothing did. A pickup was created, it sat in the pool, and the
-- only way a rider learned about it was by opening the Jobs tab and pulling to
-- refresh. Every courier app a Ghanaian rider has used works the other way
-- round: the job finds the rider. Without that the service only works while
-- somebody happens to be staring at the screen.
--
-- The matching rules are the ones `nearby_pickups` already uses, so a rider is
-- offered exactly the jobs they would have found by looking: approved, online,
-- with a reported position, within the configured radius. Keeping one
-- definition matters, because an offer for a job the feed then refuses to show
-- is worse than no offer.

-- ---------------------------------------------------------------------------
-- A category for it
-- ---------------------------------------------------------------------------

alter table public.notifications
  drop constraint if exists notifications_category;

alter table public.notifications
  add constraint notifications_category check (
    category in (
      'general', 'pickup', 'payment', 'subscription', 'account', 'promo',
      -- New. Kept separate from 'pickup' because the rider app treats it as an
      -- offer to act on rather than news to read, and because the customer app
      -- must never render one.
      'job_offer'
    )
  );

-- One offer per rider per pickup.
--
-- A job can return to the pool more than once, and the trigger below fires
-- again when it does. Without this a rider collects a pile of identical offers
-- for the same job and the unread badge becomes meaningless.
create unique index if not exists notifications_one_job_offer
  on public.notifications (user_id, ((data ->> 'pickup_id')))
  where category = 'job_offer';

-- ---------------------------------------------------------------------------
-- The offer itself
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

  -- Only an open job is worth offering. A claimed one would send riders to a
  -- job they are about to lose, which teaches them to ignore offers.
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
           'distance_m', round(m.distance_m)
         )
    from matched m
  on conflict do nothing;

  get diagnostics v_offered = row_count;
  return v_offered;
end;
$$;

comment on function public.offer_pickup_to_riders is
  'Notifies every approved, online rider within the configured radius that a pickup is open. Same matching rules as nearby_pickups.';

-- Nobody calls this directly. It runs from the trigger below, as the definer.
revoke all on function public.offer_pickup_to_riders(uuid) from public;

-- ---------------------------------------------------------------------------
-- When to offer
-- ---------------------------------------------------------------------------

create or replace function public.offer_pickup_on_change()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- A new open job, or one that has come back to the pool because an
  -- assignment fell through. Both are the same thing to a rider.
  if tg_op = 'INSERT' then
    if new.status = 'pending' and new.rider_id is null then
      perform public.offer_pickup_to_riders(new.id);
    end if;
  elsif new.status = 'pending'
    and new.rider_id is null
    and (old.rider_id is not null or old.status <> 'pending')
  then
    -- The offers from the first time round are stale: that job was taken.
    delete from public.notifications
     where category = 'job_offer'
       and data ->> 'pickup_id' = new.id::text;
    perform public.offer_pickup_to_riders(new.id);
  end if;

  return null;
end;
$$;

drop trigger if exists pickup_requests_offer_to_riders on public.pickup_requests;

create trigger pickup_requests_offer_to_riders
  after insert or update of status, rider_id on public.pickup_requests
  for each row execute function public.offer_pickup_on_change();

-- ---------------------------------------------------------------------------
-- Withdrawing an offer
-- ---------------------------------------------------------------------------
--
-- The moment somebody takes the job, every other rider's offer is a lie. They
-- are removed rather than left to be tapped, because losing a race you were
-- invited into feels like the app wasting your time, and this is the same
-- reason `claim_pickup` presents a lost race as ordinary rather than an error.

create or replace function public.withdraw_job_offers()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.rider_id is not null and old.rider_id is null then
    delete from public.notifications
     where category = 'job_offer'
       and data ->> 'pickup_id' = new.id::text
       -- The rider who took it keeps theirs, so their list still shows how
       -- they got here.
       and user_id <> new.rider_id;
  end if;
  return null;
end;
$$;

drop trigger if exists pickup_requests_withdraw_offers on public.pickup_requests;

create trigger pickup_requests_withdraw_offers
  after update of rider_id on public.pickup_requests
  for each row execute function public.withdraw_job_offers();

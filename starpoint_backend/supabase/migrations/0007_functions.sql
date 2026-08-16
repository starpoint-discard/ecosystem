-- Business logic.
--
-- Anything a client must not be trusted with lives here as a security definer
-- function: pricing, claiming, completing, charging. Each one is a single
-- transaction, so a failure part way through leaves nothing half done, and each
-- one re-checks authorisation itself because security definer bypasses RLS.

-- ---------------------------------------------------------------------------
-- Pricing
-- ---------------------------------------------------------------------------

create or replace function public.quote_pickup(
  p_waste_type_id uuid,
  p_bin_size_id   uuid,
  p_addon_ids     uuid[] default '{}'
)
returns table (base_price numeric, addons_price numeric, total_price numeric)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_base   numeric(10, 2);
  v_addons numeric(10, 2);
begin
  select w.base_price * b.price_multiplier
    into v_base
    from public.waste_types w
    join public.bin_sizes b on b.id = p_bin_size_id
   where w.id = p_waste_type_id
     and w.is_active
     and b.is_active;

  if v_base is null then
    raise exception 'That waste type or bin size is not available'
      using errcode = '23503';
  end if;

  select coalesce(sum(a.price), 0)
    into v_addons
    from public.service_addons a
   where a.id = any (p_addon_ids) and a.is_active;

  return query select round(v_base, 2), round(v_addons, 2), round(v_base + v_addons, 2);
end;
$$;

comment on function public.quote_pickup is
  'Authoritative price for a pickup. The apps display this; they never compute it.';

grant execute on function public.quote_pickup(uuid, uuid, uuid[]) to authenticated;

-- ---------------------------------------------------------------------------
-- Booking
-- ---------------------------------------------------------------------------

create or replace function public.create_pickup(
  p_address_id     uuid,
  p_waste_type_id  uuid,
  p_bin_size_id    uuid,
  p_scheduled_for  timestamptz,
  p_payment_method public.payment_method,
  p_addon_ids      uuid[] default '{}',
  p_notes          text default null,
  p_photo_paths    text[] default '{}'
)
returns public.pickup_requests
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user     uuid := (select auth.uid());
  v_location extensions.geography(Point, 4326);
  v_quote    record;
  v_pickup   public.pickup_requests;
  v_subscription public.subscriptions;
  v_discount numeric(10, 2) := 0;
begin
  if v_user is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  if p_scheduled_for < now() - interval '5 minutes' then
    raise exception 'Choose a pickup time in the future' using errcode = '23514';
  end if;

  -- Reading the address through its owner check is what stops a customer
  -- booking against someone else's address id.
  select a.location into v_location
    from public.addresses a
   where a.id = p_address_id and a.user_id = v_user;

  if v_location is null then
    raise exception 'That address does not exist' using errcode = '23503';
  end if;

  select * into v_quote
    from public.quote_pickup(p_waste_type_id, p_bin_size_id, p_addon_ids);

  -- An active subscription with allowance left covers the base price.
  select * into v_subscription
    from public.subscriptions
   where user_id = v_user
     and status = 'active'
     and current_period_end > now()
     and (pickups_included = 0 or pickups_used < pickups_included)
   for update;

  if found then
    v_discount := v_quote.base_price;
    update public.subscriptions
       set pickups_used = pickups_used + 1
     where id = v_subscription.id;
  end if;

  insert into public.pickup_requests (
    user_id, address_id, waste_type_id, bin_size_id, scheduled_for,
    payment_method, notes, photo_paths, location,
    base_price, addons_price, discount
  )
  values (
    v_user, p_address_id, p_waste_type_id, p_bin_size_id, p_scheduled_for,
    p_payment_method, p_notes, coalesce(p_photo_paths, '{}'), v_location,
    v_quote.base_price, v_quote.addons_price, v_discount
  )
  returning * into v_pickup;

  insert into public.pickup_addons (pickup_id, addon_id, price)
  select v_pickup.id, a.id, a.price
    from public.service_addons a
   where a.id = any (p_addon_ids) and a.is_active;

  insert into public.notifications (user_id, title, body, category, data)
  values (
    v_user,
    'Pickup requested',
    format('Your %s pickup is booked. Reference %s.',
           (select name from public.waste_types where id = p_waste_type_id),
           v_pickup.reference),
    'pickup',
    jsonb_build_object('pickup_id', v_pickup.id)
  );

  return v_pickup;
end;
$$;

grant execute on function public.create_pickup(
  uuid, uuid, uuid, timestamptz, public.payment_method, uuid[], text, text[]
) to authenticated;

-- ---------------------------------------------------------------------------
-- Matching
-- ---------------------------------------------------------------------------

create or replace function public.nearby_pickups(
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
  distance_m    double precision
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
    -- Not approved, not online, or no position reported yet. An empty result is
    -- the honest answer rather than an error the rider cannot act on.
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
           extensions.ST_Distance(p.location, v_location) as distance_m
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
  'Open jobs near the calling rider, nearest first. Uses the partial GiST index on open pickups.';

grant execute on function public.nearby_pickups(int, int) to authenticated;

create or replace function public.claim_pickup(p_pickup_id uuid)
returns public.pickup_requests
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider  uuid := (select auth.uid());
  v_pickup public.pickup_requests;
begin
  if not exists (
    select 1 from public.rider_profiles
     where id = v_rider and status = 'approved'
  ) then
    raise exception 'Your rider account is not approved' using errcode = '42501';
  end if;

  -- The row lock plus the status re-check is what makes two riders tapping
  -- Accept at the same instant resolve to exactly one winner. Without the lock
  -- both would read 'pending' and both would write.
  select * into v_pickup
    from public.pickup_requests
   where id = p_pickup_id
   for update;

  if not found then
    raise exception 'That job no longer exists' using errcode = 'P0002';
  end if;

  if v_pickup.status <> 'pending' or v_pickup.rider_id is not null then
    raise exception 'That job has already been taken' using errcode = '23505';
  end if;

  update public.pickup_requests
     set rider_id = v_rider,
         status   = 'claimed'
   where id = p_pickup_id
  returning * into v_pickup;

  insert into public.notifications (user_id, title, body, category, data)
  values (
    v_pickup.user_id,
    'A rider is on the way',
    format('Your pickup %s has been accepted.', v_pickup.reference),
    'pickup',
    jsonb_build_object('pickup_id', v_pickup.id)
  );

  return v_pickup;
end;
$$;

grant execute on function public.claim_pickup(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Completion
-- ---------------------------------------------------------------------------

create or replace function public.complete_pickup(p_pickup_id uuid)
returns public.pickup_requests
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider      uuid := (select auth.uid());
  v_pickup     public.pickup_requests;
  v_commission numeric(10, 2);
  v_rate       numeric;
begin
  select * into v_pickup
    from public.pickup_requests
   where id = p_pickup_id
   for update;

  if not found then
    raise exception 'That job no longer exists' using errcode = 'P0002';
  end if;

  if v_pickup.rider_id is distinct from v_rider and not public.is_admin() then
    raise exception 'That job is not assigned to you' using errcode = '42501';
  end if;

  if v_pickup.status = 'completed' then
    raise exception 'That job is already complete' using errcode = '23505';
  end if;

  update public.pickup_requests
     set status = 'completed'
   where id = p_pickup_id
  returning * into v_pickup;

  -- Commission rate is operational configuration, not a constant in code.
  select coalesce((value ->> 'value')::numeric, 0.20)
    into v_rate
    from public.app_settings
   where key = 'rider_commission_rate';

  v_commission := round(v_pickup.total_price * coalesce(v_rate, 0.20), 2);

  -- The unique constraint on pickup_id means a repeated completion cannot pay
  -- a rider twice, even if this function is somehow called concurrently.
  insert into public.rider_earnings (rider_id, pickup_id, gross, commission)
  values (v_pickup.rider_id, v_pickup.id, v_pickup.total_price, v_commission)
  on conflict (pickup_id) do nothing;

  update public.rider_profiles
     set completed_pickups = completed_pickups + 1
   where id = v_pickup.rider_id;

  -- Cash is collected at the door, so the payment settles at completion.
  if v_pickup.payment_method = 'cash_on_pickup' and v_pickup.total_price > 0 then
    insert into public.payments (user_id, pickup_id, method, status, amount, paid_at)
    values (v_pickup.user_id, v_pickup.id, 'cash_on_pickup', 'paid',
            v_pickup.total_price, now())
    on conflict do nothing;
  end if;

  insert into public.notifications (user_id, title, body, category, data)
  values (
    v_pickup.user_id,
    'Pickup complete',
    format('Your pickup %s is done. Thanks for keeping Ghana clean.', v_pickup.reference),
    'pickup',
    jsonb_build_object('pickup_id', v_pickup.id)
  );

  return v_pickup;
end;
$$;

grant execute on function public.complete_pickup(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Cancellation
-- ---------------------------------------------------------------------------

create or replace function public.cancel_pickup(p_pickup_id uuid, p_reason text default null)
returns public.pickup_requests
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user   uuid := (select auth.uid());
  v_pickup public.pickup_requests;
begin
  select * into v_pickup
    from public.pickup_requests
   where id = p_pickup_id
   for update;

  if not found then
    raise exception 'That pickup no longer exists' using errcode = 'P0002';
  end if;

  if v_pickup.user_id <> v_user and not public.is_admin() then
    raise exception 'That is not your pickup' using errcode = '42501';
  end if;

  if v_pickup.status in ('completed', 'cancelled', 'failed') then
    raise exception 'That pickup can no longer be cancelled' using errcode = '23514';
  end if;

  if v_pickup.status not in ('pending', 'claimed', 'en_route') then
    raise exception 'The rider has already arrived; contact support instead'
      using errcode = '23514';
  end if;

  update public.pickup_requests
     set status = 'cancelled',
         cancellation_reason = p_reason
   where id = p_pickup_id
  returning * into v_pickup;

  -- Hand the subscription allowance back, since the pickup never happened.
  if v_pickup.discount > 0 then
    update public.subscriptions
       set pickups_used = greatest(pickups_used - 1, 0)
     where user_id = v_pickup.user_id and status = 'active';
  end if;

  update public.payments
     set status = 'cancelled'
   where pickup_id = p_pickup_id and status in ('pending', 'processing');

  if v_pickup.rider_id is not null then
    insert into public.notifications (user_id, title, body, category, data)
    values (
      v_pickup.rider_id,
      'Job cancelled',
      format('Pickup %s was cancelled by the customer.', v_pickup.reference),
      'pickup',
      jsonb_build_object('pickup_id', v_pickup.id)
    );
  end if;

  return v_pickup;
end;
$$;

grant execute on function public.cancel_pickup(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Rider onboarding
-- ---------------------------------------------------------------------------

create or replace function public.register_as_rider(
  p_vehicle_type         text,
  p_vehicle_registration text default null,
  p_licence_number       text default null
)
returns public.rider_profiles
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user  uuid := (select auth.uid());
  v_rider public.rider_profiles;
begin
  if v_user is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  -- Applying makes someone a rider awaiting review, never an approved one.
  -- Approval is an admin decision, guarded separately in 0003.
  insert into public.rider_profiles (id, vehicle_type, vehicle_registration, licence_number, status)
  values (v_user, p_vehicle_type, p_vehicle_registration, p_licence_number, 'pending')
  on conflict (id) do update
    set vehicle_type = excluded.vehicle_type,
        vehicle_registration = excluded.vehicle_registration,
        licence_number = excluded.licence_number
  returning * into v_rider;

  update public.profiles set role = 'rider' where id = v_user and role = 'user';

  return v_rider;
end;
$$;

grant execute on function public.register_as_rider(text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Admin: rider verification
-- ---------------------------------------------------------------------------

create or replace function public.review_rider(
  p_rider_id uuid,
  p_approve  boolean,
  p_reason   text default null
)
returns public.rider_profiles
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider  public.rider_profiles;
  v_before jsonb;
begin
  if not public.is_admin() then
    raise exception 'Administrator only' using errcode = '42501';
  end if;

  select to_jsonb(r) into v_before from public.rider_profiles r where r.id = p_rider_id;
  if v_before is null then
    raise exception 'No such rider' using errcode = 'P0002';
  end if;

  update public.rider_profiles
     set status = case when p_approve then 'approved' else 'rejected' end,
         reviewed_by = (select auth.uid()),
         reviewed_at = now(),
         rejection_reason = case when p_approve then null else p_reason end,
         is_online = case when p_approve then is_online else false end
   where id = p_rider_id
  returning * into v_rider;

  perform public.write_audit_log(
    case when p_approve then 'rider.approved' else 'rider.rejected' end,
    'rider_profiles', p_rider_id::text, v_before, to_jsonb(v_rider)
  );

  insert into public.notifications (user_id, title, body, category)
  values (
    p_rider_id,
    case when p_approve then 'You are approved to ride' else 'Application not approved' end,
    coalesce(p_reason, case when p_approve
      then 'You can now go online and start accepting jobs.'
      else 'Please contact support for details.' end),
    'account'
  );

  return v_rider;
end;
$$;

grant execute on function public.review_rider(uuid, boolean, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Notifications helper
-- ---------------------------------------------------------------------------

create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns int
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_count int;
begin
  update public.notifications
     set read_at = now()
   where user_id = (select auth.uid())
     and read_at is null
     and (p_ids is null or id = any (p_ids));
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

grant execute on function public.mark_notifications_read(uuid[]) to authenticated;

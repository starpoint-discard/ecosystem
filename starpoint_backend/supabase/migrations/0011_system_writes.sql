-- Two fixes found by the row level security suite.
--
-- 1. security definer changes privileges, not identity.
--
--    Inside complete_pickup the caller is still the rider as far as auth.uid()
--    is concerned, so when the function bumped rider_profiles.completed_pickups
--    the verification guard fired and refused it. The function is the trusted
--    path, but it had no way to say so.
--
--    The fix is a transaction local flag that only these functions set, which
--    is_privileged() then recognises. It cannot be forged from a client:
--    PostgREST exposes no way to call set_config, and the flag is scoped to the
--    transaction, which for an RPC call is exactly that one call.
--
-- 2. review_rider produced text where the column wanted rider_status.
--
--    A case expression over string literals is text, and Postgres will not
--    silently coerce that into an enum, so approving a rider always failed.

create or replace function public.is_privileged()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    public.is_admin()
    -- Trusted server side context: service role, Edge Function, migration.
    or (select auth.uid()) is null
    -- A write originating inside one of the business functions below.
    or coalesce(current_setting('spd.system_write', true), '') = 'on';
$$;

-- ---------------------------------------------------------------------------
-- complete_pickup: mark the write as system originated, so the rider counter
-- and the earnings row are allowed through the guards.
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

  -- Authorisation has been checked above; everything after this point is the
  -- system acting, not the rider.
  perform set_config('spd.system_write', 'on', true);

  update public.pickup_requests
     set status = 'completed'
   where id = p_pickup_id
  returning * into v_pickup;

  select coalesce((value ->> 'value')::numeric, 0.20)
    into v_rate
    from public.app_settings
   where key = 'rider_commission_rate';

  v_commission := round(v_pickup.total_price * coalesce(v_rate, 0.20), 2);

  insert into public.rider_earnings (rider_id, pickup_id, gross, commission)
  values (v_pickup.rider_id, v_pickup.id, v_pickup.total_price, v_commission)
  on conflict (pickup_id) do nothing;

  update public.rider_profiles
     set completed_pickups = completed_pickups + 1
   where id = v_pickup.rider_id;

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

-- ---------------------------------------------------------------------------
-- review_rider: cast the case expression to the enum.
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

  perform set_config('spd.system_write', 'on', true);

  update public.rider_profiles
     set status = (case when p_approve then 'approved' else 'rejected' end)::public.rider_status,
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

-- ---------------------------------------------------------------------------
-- claim_pickup and cancel_pickup also write past guards on behalf of the system.
-- ---------------------------------------------------------------------------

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

  perform set_config('spd.system_write', 'on', true);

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

  perform set_config('spd.system_write', 'on', true);

  update public.pickup_requests
     set status = 'cancelled',
         cancellation_reason = p_reason
   where id = p_pickup_id
  returning * into v_pickup;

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

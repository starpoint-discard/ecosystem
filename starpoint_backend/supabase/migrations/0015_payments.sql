-- Payment, subscription and event plan operations.
--
-- Money never moves on a client's say so. Each function below authorises the
-- caller, then does its work in one transaction so a failure part way through
-- cannot leave a pickup paid but unrecorded, or a subscription active but
-- unbilled.
--
-- The provider itself is deliberately outside the database. Postgres has no
-- business making outbound HTTP calls on a user's request path, so an Edge
-- Function talks to the mobile money provider and calls `settle_payment` with
-- the outcome. Until a provider is configured the same functions work against
-- the stub, so the whole flow is exercisable today.

-- ---------------------------------------------------------------------------
-- Starting a charge
-- ---------------------------------------------------------------------------

create or replace function public.begin_payment(
  p_pickup_id         uuid default null,
  p_subscription_id   uuid default null,
  p_payment_method_id uuid default null
)
returns public.payments
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user    uuid := (select auth.uid());
  v_amount  numeric(10, 2);
  v_method  public.payment_method;
  v_wallet  public.payment_methods;
  v_payment public.payments;
  v_existing public.payments;
begin
  if v_user is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if (p_pickup_id is not null)::int + (p_subscription_id is not null)::int <> 1 then
    raise exception 'Pay for exactly one pickup or one subscription'
      using errcode = '23514';
  end if;

  if p_pickup_id is not null then
    -- Locking the pickup is what makes a double tap on Confirm resolve to one
    -- charge rather than two.
    select total_price, payment_method
      into v_amount, v_method
      from public.pickup_requests
     where id = p_pickup_id and user_id = v_user
     for update;

    if not found then
      raise exception 'That pickup does not exist' using errcode = '23503';
    end if;
  else
    select price into v_amount
      from public.subscriptions
     where id = p_subscription_id and user_id = v_user
     for update;

    if not found then
      raise exception 'That subscription does not exist' using errcode = '23503';
    end if;
    v_method := 'mobile_money';
  end if;

  if v_amount is null or v_amount <= 0 then
    raise exception 'There is nothing to pay' using errcode = '23514';
  end if;

  -- A live charge already exists: hand the same one back rather than creating a
  -- second. The partial unique index would refuse it anyway, and returning the
  -- existing row lets the app resume where it left off.
  select * into v_existing
    from public.payments
   where pickup_id is not distinct from p_pickup_id
     and subscription_id is not distinct from p_subscription_id
     and status in ('pending', 'processing', 'paid');

  if found then
    if v_existing.status = 'paid' then
      raise exception 'That has already been paid' using errcode = '23505';
    end if;
    return v_existing;
  end if;

  if p_payment_method_id is not null then
    select * into v_wallet
      from public.payment_methods
     where id = p_payment_method_id and user_id = v_user;

    if not found then
      raise exception 'That wallet does not belong to you' using errcode = '42501';
    end if;
    v_method := 'mobile_money';
  elsif v_method = 'mobile_money' then
    raise exception 'Choose a wallet to pay with' using errcode = '23514';
  end if;

  perform set_config('spd.system_write', 'on', true);

  insert into public.payments (
    user_id, pickup_id, subscription_id, payment_method_id, method, status, amount
  )
  values (
    v_user, p_pickup_id, p_subscription_id, p_payment_method_id, v_method,
    case when v_method = 'cash_on_pickup' then 'pending' else 'processing' end,
    v_amount
  )
  returning * into v_payment;

  return v_payment;
end;
$$;

grant execute on function public.begin_payment(uuid, uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Settling a charge
--
-- Called by the Edge Function that talked to the provider, never by an app.
-- Restricted to privileged callers precisely because it is what marks money as
-- received.
-- ---------------------------------------------------------------------------

create or replace function public.settle_payment(
  p_payment_id         uuid,
  p_success            boolean,
  p_provider           text default null,
  p_provider_reference text default null,
  p_payload            jsonb default null,
  p_failure_reason     text default null
)
returns public.payments
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_payment public.payments;
begin
  if not public.is_privileged() then
    raise exception 'Payments are settled by the payment service, not by a client'
      using errcode = '42501';
  end if;

  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found then
    raise exception 'No such payment' using errcode = 'P0002';
  end if;

  -- Providers retry webhooks. Settling an already settled payment must be a
  -- no-op rather than a second success.
  if v_payment.status in ('paid', 'refunded') then
    return v_payment;
  end if;

  perform set_config('spd.system_write', 'on', true);

  update public.payments
     set status = case when p_success then 'paid' else 'failed' end,
         provider = coalesce(p_provider, provider),
         provider_reference = coalesce(p_provider_reference, provider_reference),
         provider_payload = coalesce(p_payload, provider_payload),
         failure_reason = case when p_success then null else p_failure_reason end,
         paid_at = case when p_success then now() else null end
   where id = p_payment_id
  returning * into v_payment;

  -- A paid subscription starts its period from the moment payment lands.
  if p_success and v_payment.subscription_id is not null then
    update public.subscriptions
       set status = 'active',
           started_at = now(),
           current_period_end = now() + interval '1 month'
     where id = v_payment.subscription_id;
  end if;

  insert into public.notifications (user_id, title, body, category, data)
  values (
    v_payment.user_id,
    case when p_success then 'Payment received' else 'Payment failed' end,
    case when p_success
      then format('We received GHS %s. Reference %s.', v_payment.amount, v_payment.reference)
      else coalesce(p_failure_reason, 'Your payment did not go through. Please try again.')
    end,
    'payment',
    jsonb_build_object('payment_id', v_payment.id, 'pickup_id', v_payment.pickup_id)
  );

  return v_payment;
end;
$$;

revoke execute on function public.settle_payment(uuid, boolean, text, text, jsonb, text) from public;

-- ---------------------------------------------------------------------------
-- Subscriptions
-- ---------------------------------------------------------------------------

create or replace function public.subscribe(p_plan_id uuid)
returns public.subscriptions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user         uuid := (select auth.uid());
  v_plan         public.subscription_plans;
  v_subscription public.subscriptions;
begin
  if v_user is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into v_plan
    from public.subscription_plans
   where id = p_plan_id and is_active;

  if not found then
    raise exception 'That plan is not available' using errcode = '23503';
  end if;

  -- One live subscription per customer, enforced by a unique index as well.
  -- Checking here turns a constraint violation into a message that explains.
  if exists (
    select 1 from public.subscriptions where user_id = v_user and status = 'active'
  ) then
    raise exception 'You already have an active subscription' using errcode = '23505';
  end if;

  perform set_config('spd.system_write', 'on', true);

  -- Created past due rather than active: entitlement begins when the payment
  -- lands, not when the button is tapped.
  insert into public.subscriptions (
    user_id, plan_id, status, price, pickups_included, current_period_end
  )
  values (
    v_user, p_plan_id, 'past_due', v_plan.price, v_plan.pickups_included,
    now() + interval '1 month'
  )
  returning * into v_subscription;

  return v_subscription;
end;
$$;

grant execute on function public.subscribe(uuid) to authenticated;

create or replace function public.cancel_subscription(p_subscription_id uuid)
returns public.subscriptions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user         uuid := (select auth.uid());
  v_subscription public.subscriptions;
begin
  select * into v_subscription
    from public.subscriptions
   where id = p_subscription_id
   for update;

  if not found then
    raise exception 'No such subscription' using errcode = 'P0002';
  end if;
  if v_subscription.user_id <> v_user and not public.is_admin() then
    raise exception 'That is not your subscription' using errcode = '42501';
  end if;
  if v_subscription.status = 'cancelled' then
    return v_subscription;
  end if;

  perform set_config('spd.system_write', 'on', true);

  -- Cancelling stops the renewal, it does not claw back the period already
  -- paid for, so current_period_end is left alone.
  update public.subscriptions
     set status = 'cancelled',
         cancelled_at = now(),
         auto_renew = false
   where id = p_subscription_id
  returning * into v_subscription;

  return v_subscription;
end;
$$;

grant execute on function public.cancel_subscription(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Event plans
-- ---------------------------------------------------------------------------

create or replace function public.book_event_plan(
  p_event_type    text,
  p_location_text text,
  p_starts_at     timestamptz,
  p_contact_name  text,
  p_contact_phone text,
  p_description   text default '',
  p_ends_at       timestamptz default null,
  p_attendees     int default null,
  p_lat           double precision default null,
  p_lng           double precision default null
)
returns public.event_plans
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user  uuid := (select auth.uid());
  v_event public.event_plans;
begin
  if v_user is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if length(btrim(coalesce(p_event_type, ''))) = 0 then
    raise exception 'Tell us what kind of event this is' using errcode = '23514';
  end if;
  if p_starts_at < now() then
    raise exception 'Choose a start time in the future' using errcode = '23514';
  end if;

  insert into public.event_plans (
    user_id, event_type, description, location_text, location,
    starts_at, ends_at, contact_name, contact_phone, attendees_estimate
  )
  values (
    v_user, btrim(p_event_type), coalesce(p_description, ''), p_location_text,
    case
      when p_lat is not null and p_lng is not null
        then extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography
      else null
    end,
    p_starts_at, p_ends_at, p_contact_name, p_contact_phone, p_attendees
  )
  returning * into v_event;

  insert into public.notifications (user_id, title, body, category, data)
  values (
    v_user,
    'Event plan received',
    format('We have your request for %s. Reference %s. We will send a quote shortly.',
           v_event.event_type, v_event.reference),
    'general',
    jsonb_build_object('event_plan_id', v_event.id)
  );

  return v_event;
end;
$$;

grant execute on function public.book_event_plan(
  text, text, timestamptz, text, text, text, timestamptz, int, double precision, double precision
) to authenticated;

-- ---------------------------------------------------------------------------
-- Rider payouts
-- ---------------------------------------------------------------------------

create or replace function public.request_payout()
returns public.rider_payouts
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider   uuid := (select auth.uid());
  v_amount  numeric(10, 2);
  v_payout  public.rider_payouts;
  v_wallet  record;
begin
  if not exists (
    select 1 from public.rider_profiles where id = v_rider and status = 'approved'
  ) then
    raise exception 'Only an approved rider can request a payout' using errcode = '42501';
  end if;

  -- Locking the unpaid rows is what stops two taps producing two payouts for
  -- the same earnings.
  select coalesce(sum(net), 0) into v_amount
    from public.rider_earnings
   where rider_id = v_rider and payout_id is null
   for update;

  if v_amount <= 0 then
    raise exception 'You have no earnings to withdraw yet' using errcode = '23514';
  end if;

  select provider, phone into v_wallet
    from public.payment_methods
   where user_id = v_rider
   order by is_default desc, created_at
   limit 1;

  perform set_config('spd.system_write', 'on', true);

  insert into public.rider_payouts (rider_id, amount, provider, phone)
  values (v_rider, v_amount, v_wallet.provider, v_wallet.phone)
  returning * into v_payout;

  -- Claiming the earnings in the same transaction is what makes the amount and
  -- the payout agree; doing it afterwards would leave a window for a double
  -- request.
  update public.rider_earnings
     set payout_id = v_payout.id
   where rider_id = v_rider and payout_id is null;

  return v_payout;
end;
$$;

grant execute on function public.request_payout() to authenticated;

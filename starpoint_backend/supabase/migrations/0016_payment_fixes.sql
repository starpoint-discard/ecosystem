-- Three faults in the payment functions, all found by the payments suite.
--
-- 1. begin_payment never ran. A `case` over string literals is text, and
--    Postgres will not coerce that into the payment_status enum, so every
--    charge failed at the insert. Same class as the review_rider fault in 0011.
--
-- 2. request_payout never ran. `select sum(...) ... for update` is rejected:
--    FOR UPDATE cannot be combined with an aggregate. The lock and the total
--    have to be taken as two statements.
--
-- 3. settle_payment was unreachable. Revoking EXECUTE from PUBLIC also removed
--    it from service_role, and PostgREST hides functions the calling role
--    cannot execute, so the payment service got "function not found" rather
--    than a permission error. The intent was to close it to clients, not to
--    close it to the service that exists to call it.

-- ---------------------------------------------------------------------------
-- 1. Cast the status expression.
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
  v_user     uuid := (select auth.uid());
  v_amount   numeric(10, 2);
  v_method   public.payment_method;
  v_wallet   public.payment_methods;
  v_payment  public.payments;
  v_existing public.payments;
begin
  if v_user is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if (p_pickup_id is not null)::int + (p_subscription_id is not null)::int <> 1 then
    raise exception 'Pay for exactly one pickup or one subscription' using errcode = '23514';
  end if;

  if p_pickup_id is not null then
    -- Locking the target is what makes two concurrent taps resolve to one
    -- charge: the second waits here, then finds the first below.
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
    (case when v_method = 'cash_on_pickup' then 'pending' else 'processing' end)::public.payment_status,
    v_amount
  )
  returning * into v_payment;

  return v_payment;
end;
$$;

grant execute on function public.begin_payment(uuid, uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Take the lock and the total separately.
-- ---------------------------------------------------------------------------

create or replace function public.request_payout()
returns public.rider_payouts
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider  uuid := (select auth.uid());
  v_amount numeric(10, 2);
  v_payout public.rider_payouts;
  v_wallet record;
begin
  if not exists (
    select 1 from public.rider_profiles where id = v_rider and status = 'approved'
  ) then
    raise exception 'Only an approved rider can request a payout' using errcode = '42501';
  end if;

  -- Lock first. FOR UPDATE cannot sit on an aggregate, so the rows are locked
  -- in their own statement and the total is read from the same locked set.
  perform 1
     from public.rider_earnings
    where rider_id = v_rider and payout_id is null
      for update;

  select coalesce(sum(net), 0) into v_amount
    from public.rider_earnings
   where rider_id = v_rider and payout_id is null;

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

  update public.rider_earnings
     set payout_id = v_payout.id
   where rider_id = v_rider and payout_id is null;

  return v_payout;
end;
$$;

grant execute on function public.request_payout() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Close settle_payment to clients, but leave it open to the service.
--
-- The function also re-checks is_privileged() itself, so this grant is the
-- outer of two locks rather than the only one.
-- ---------------------------------------------------------------------------

grant execute on function public.settle_payment(uuid, boolean, text, text, jsonb, text)
  to service_role;

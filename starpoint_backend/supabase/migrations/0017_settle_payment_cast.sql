-- settle_payment could never mark a charge paid.
--
-- `case when p_success then 'paid' else 'failed' end` is text, and Postgres
-- will not coerce that into the payment_status enum. This is the third time
-- this shape has bitten (review_rider in 0011, begin_payment in 0016), so every
-- migration was scanned for the same pattern: this was the last one left, and
-- the other `case` assignments target text, boolean or timestamp columns where
-- the coercion is legitimate.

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

  -- Providers retry webhooks, so settling an already settled payment is a
  -- no-op rather than a second success with a fresh timestamp.
  if v_payment.status in ('paid', 'refunded') then
    return v_payment;
  end if;

  perform set_config('spd.system_write', 'on', true);

  update public.payments
     set status = (case when p_success then 'paid' else 'failed' end)::public.payment_status,
         provider = coalesce(p_provider, provider),
         provider_reference = coalesce(p_provider_reference, provider_reference),
         provider_payload = coalesce(p_payload, provider_payload),
         failure_reason = case when p_success then null else p_failure_reason end,
         paid_at = case when p_success then now() else null end
   where id = p_payment_id
  returning * into v_payment;

  -- Entitlement starts when the money lands, not when the button was tapped.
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

revoke execute on function public.settle_payment(uuid, boolean, text, text, jsonb, text)
  from anon, authenticated;
grant execute on function public.settle_payment(uuid, boolean, text, text, jsonb, text)
  to service_role;

-- Booking was not idempotent, so a double tap charged the customer twice.
--
-- Two `create_pickup` calls in flight at once produced two pickups with two
-- references and two charges. That is not a rare edge: it is what an impatient
-- tap on a slow connection produces, which is the normal case for this service.
-- Payments were already protected by a partial unique index; booking was not.
--
-- The fix is a client supplied request id. The client generates one uuid per
-- attempt and reuses it on retry, so the database can tell a genuine second
-- booking from the same booking arriving twice. A partial unique index makes
-- that guarantee real even under true concurrency, where a read-then-write
-- check would still race.

alter table public.pickup_requests
  add column if not exists client_request_id uuid;

alter table public.event_plans
  add column if not exists client_request_id uuid;

-- Scoped per user: two customers generating the same uuid is vanishingly
-- unlikely, but scoping costs nothing and removes the question entirely.
create unique index if not exists pickup_requests_client_request_key
  on public.pickup_requests (user_id, client_request_id)
  where client_request_id is not null;

create unique index if not exists event_plans_client_request_key
  on public.event_plans (user_id, client_request_id)
  where client_request_id is not null;

comment on column public.pickup_requests.client_request_id is
  'Client generated idempotency key. Reused on retry so a repeat is not a new booking.';

-- ---------------------------------------------------------------------------
-- create_pickup, now idempotent
-- ---------------------------------------------------------------------------

create or replace function public.create_pickup(
  p_address_id      uuid,
  p_waste_type_id   uuid,
  p_bin_size_id     uuid,
  p_scheduled_for   timestamptz,
  p_payment_method  public.payment_method,
  p_addon_ids       uuid[] default '{}',
  p_notes           text default null,
  p_photo_paths     text[] default '{}',
  p_client_request_id uuid default null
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

  -- Same request arriving again: hand back what was already created rather
  -- than booking a second collection.
  if p_client_request_id is not null then
    select * into v_pickup
      from public.pickup_requests
     where user_id = v_user and client_request_id = p_client_request_id;
    if found then
      return v_pickup;
    end if;
  end if;

  if p_scheduled_for < now() - interval '5 minutes' then
    raise exception 'Choose a pickup time in the future' using errcode = '23514';
  end if;

  select a.location into v_location
    from public.addresses a
   where a.id = p_address_id and a.user_id = v_user;

  if v_location is null then
    raise exception 'That address does not exist' using errcode = '23503';
  end if;

  select * into v_quote
    from public.quote_pickup(p_waste_type_id, p_bin_size_id, p_addon_ids);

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

  begin
    insert into public.pickup_requests (
      user_id, address_id, waste_type_id, bin_size_id, scheduled_for,
      payment_method, notes, photo_paths, location,
      base_price, addons_price, discount, client_request_id
    )
    values (
      v_user, p_address_id, p_waste_type_id, p_bin_size_id, p_scheduled_for,
      p_payment_method, p_notes, coalesce(p_photo_paths, '{}'), v_location,
      v_quote.base_price, v_quote.addons_price, v_discount, p_client_request_id
    )
    returning * into v_pickup;
  exception when unique_violation then
    -- The other call won the race between the check above and this insert.
    -- Return its result; the customer asked to book once and booked once.
    select * into v_pickup
      from public.pickup_requests
     where user_id = v_user and client_request_id = p_client_request_id;

    if v_subscription.id is not null then
      update public.subscriptions
         set pickups_used = greatest(pickups_used - 1, 0)
       where id = v_subscription.id;
    end if;
    return v_pickup;
  end;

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
  uuid, uuid, uuid, timestamptz, public.payment_method, uuid[], text, text[], uuid
) to authenticated;

-- ---------------------------------------------------------------------------
-- book_event_plan, now idempotent on the same terms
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
  p_lng           double precision default null,
  p_client_request_id uuid default null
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

  if p_client_request_id is not null then
    select * into v_event
      from public.event_plans
     where user_id = v_user and client_request_id = p_client_request_id;
    if found then
      return v_event;
    end if;
  end if;

  if length(btrim(coalesce(p_event_type, ''))) = 0 then
    raise exception 'Tell us what kind of event this is' using errcode = '23514';
  end if;
  if p_starts_at < now() then
    raise exception 'Choose a start time in the future' using errcode = '23514';
  end if;

  begin
    insert into public.event_plans (
      user_id, event_type, description, location_text, location,
      starts_at, ends_at, contact_name, contact_phone, attendees_estimate,
      client_request_id
    )
    values (
      v_user, btrim(p_event_type), coalesce(p_description, ''), p_location_text,
      case
        when p_lat is not null and p_lng is not null
          then extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)::extensions.geography
        else null
      end,
      p_starts_at, p_ends_at, p_contact_name, p_contact_phone, p_attendees,
      p_client_request_id
    )
    returning * into v_event;
  exception when unique_violation then
    select * into v_event
      from public.event_plans
     where user_id = v_user and client_request_id = p_client_request_id;
    return v_event;
  end;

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
  text, text, timestamptz, text, text, text, timestamptz, int,
  double precision, double precision, uuid
) to authenticated;

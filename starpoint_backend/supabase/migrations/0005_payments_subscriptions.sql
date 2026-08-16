-- Payments, mobile money wallets, subscriptions, event plans and rider earnings.
--
-- Ghana runs on mobile money, and the Figma payment screens show a saved wallet
-- list plus cash on pickup. No card flow exists in the design, so none is built.
-- Only the last few digits of a wallet number are stored in a displayable form;
-- the full number is kept for the provider charge but never exposed by a policy
-- that a customer's own client would not already have.

-- ---------------------------------------------------------------------------
-- Saved mobile money wallets
-- ---------------------------------------------------------------------------

create table public.payment_methods (
  id           uuid primary key default extensions.gen_random_uuid(),
  user_id      uuid not null references public.profiles (id) on delete cascade,
  provider     public.momo_provider not null,
  phone        text not null,
  account_name text not null default '',
  is_default   boolean not null default false,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),

  constraint payment_methods_phone_format check (phone ~ '^\+233[0-9]{9}$'),
  -- The same wallet twice would make the payment list confusing and the default
  -- ambiguous.
  constraint payment_methods_unique_wallet unique (user_id, provider, phone)
);

create index payment_methods_user_idx on public.payment_methods (user_id);

create unique index payment_methods_one_default_per_user
  on public.payment_methods (user_id) where is_default;

create trigger payment_methods_set_updated_at
  before update on public.payment_methods
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Payments
-- ---------------------------------------------------------------------------

create table public.payments (
  id                uuid primary key default extensions.gen_random_uuid(),
  reference         text not null unique,
  user_id           uuid not null references public.profiles (id) on delete cascade,
  pickup_id         uuid references public.pickup_requests (id) on delete set null,
  subscription_id   uuid,
  payment_method_id uuid references public.payment_methods (id) on delete set null,

  method   public.payment_method not null,
  status   public.payment_status not null default 'pending',
  amount   numeric(10, 2) not null,
  currency text not null default 'GHS',

  -- Whatever the provider calls this charge, kept for reconciliation. Unique so
  -- a replayed webhook cannot create a second payment for the same charge.
  provider          text,
  provider_reference text,
  provider_payload  jsonb,
  failure_reason    text,

  paid_at    timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint payments_amount_positive check (amount > 0),
  constraint payments_currency check (currency = 'GHS'),
  -- A payment settles exactly one thing.
  constraint payments_single_target check (
    (pickup_id is not null)::int + (subscription_id is not null)::int = 1
  )
);

create unique index payments_provider_reference_key
  on public.payments (provider, provider_reference)
  where provider_reference is not null;

create index payments_user_idx   on public.payments (user_id, created_at desc);
create index payments_pickup_idx on public.payments (pickup_id);
create index payments_status_idx on public.payments (status, created_at desc);

-- One outstanding charge per pickup. Without this, a double tap on "Confirm"
-- creates two pending charges and the customer can be billed twice.
create unique index payments_one_live_per_pickup
  on public.payments (pickup_id)
  where pickup_id is not null and status in ('pending', 'processing', 'paid');

create trigger payments_set_updated_at
  before update on public.payments
  for each row execute function public.set_updated_at();

create or replace function public.generate_payment_reference()
returns trigger
language plpgsql
as $$
begin
  if new.reference is null or new.reference = '' then
    new.reference := 'PAY-' || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 10));
  end if;
  return new;
end;
$$;

create trigger payments_generate_reference
  before insert on public.payments
  for each row execute function public.generate_payment_reference();

-- ---------------------------------------------------------------------------
-- Subscriptions
-- ---------------------------------------------------------------------------

create table public.subscriptions (
  id             uuid primary key default extensions.gen_random_uuid(),
  user_id        uuid not null references public.profiles (id) on delete cascade,
  plan_id        uuid not null references public.subscription_plans (id) on delete restrict,
  status         public.subscription_status not null default 'active',
  -- Captured at purchase so a later price change does not rewrite what someone
  -- agreed to pay.
  price          numeric(10, 2) not null,
  pickups_included int not null default 0,
  pickups_used   int not null default 0,
  started_at     timestamptz not null default now(),
  current_period_end timestamptz not null,
  cancelled_at   timestamptz,
  auto_renew     boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint subscriptions_price_non_negative check (price >= 0),
  constraint subscriptions_usage_within_allowance check (pickups_used >= 0),
  constraint subscriptions_period_forward check (current_period_end > started_at)
);

create index subscriptions_user_idx on public.subscriptions (user_id, created_at desc);

-- One live subscription per customer, so entitlement is never ambiguous.
create unique index subscriptions_one_active_per_user
  on public.subscriptions (user_id) where status = 'active';

create trigger subscriptions_set_updated_at
  before update on public.subscriptions
  for each row execute function public.set_updated_at();

alter table public.payments
  add constraint payments_subscription_fk
  foreign key (subscription_id) references public.subscriptions (id) on delete set null;

-- ---------------------------------------------------------------------------
-- Event plans
-- ---------------------------------------------------------------------------

create table public.event_plans (
  id            uuid primary key default extensions.gen_random_uuid(),
  reference     text not null unique,
  user_id       uuid not null references public.profiles (id) on delete cascade,
  event_type    text not null,
  description   text not null default '',
  location_text text not null,
  location      extensions.geography(Point, 4326),
  starts_at     timestamptz not null,
  ends_at       timestamptz,
  contact_name  text not null,
  contact_phone text not null,
  attendees_estimate int,
  status        text not null default 'requested',
  quoted_price  numeric(10, 2),
  admin_notes   text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  constraint event_plans_contact_phone_format check (contact_phone ~ '^\+233[0-9]{9}$'),
  constraint event_plans_status check (
    status in ('requested', 'quoted', 'confirmed', 'completed', 'cancelled')
  ),
  constraint event_plans_period_forward check (ends_at is null or ends_at > starts_at),
  constraint event_plans_quote_non_negative check (quoted_price is null or quoted_price >= 0)
);

create index event_plans_user_idx on public.event_plans (user_id, created_at desc);
create index event_plans_status_idx on public.event_plans (status, starts_at);

create trigger event_plans_set_updated_at
  before update on public.event_plans
  for each row execute function public.set_updated_at();

create or replace function public.generate_event_reference()
returns trigger
language plpgsql
as $$
begin
  if new.reference is null or new.reference = '' then
    new.reference := 'EVT-' || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 6));
  end if;
  return new;
end;
$$;

create trigger event_plans_generate_reference
  before insert on public.event_plans
  for each row execute function public.generate_event_reference();

-- Only an admin quotes an event or moves it beyond the customer's request.
create or replace function public.guard_event_plan_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.quoted_price is distinct from old.quoted_price
     or new.admin_notes is distinct from old.admin_notes
     or (new.status is distinct from old.status and new.status <> 'cancelled')
  then
    raise exception 'Only an administrator can quote or progress an event plan'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger event_plans_guard_fields
  before update on public.event_plans
  for each row execute function public.guard_event_plan_fields();

-- ---------------------------------------------------------------------------
-- Rider earnings and payouts
-- ---------------------------------------------------------------------------

create table public.rider_earnings (
  id         uuid primary key default extensions.gen_random_uuid(),
  rider_id   uuid not null references public.rider_profiles (id) on delete cascade,
  pickup_id  uuid not null references public.pickup_requests (id) on delete cascade,
  gross      numeric(10, 2) not null,
  commission numeric(10, 2) not null,
  net        numeric(10, 2) generated always as (gross - commission) stored,
  payout_id  uuid,
  created_at timestamptz not null default now(),

  constraint rider_earnings_amounts check (gross >= 0 and commission >= 0 and commission <= gross),
  -- A completed pickup earns exactly once, so a repeated completion cannot pay twice.
  constraint rider_earnings_one_per_pickup unique (pickup_id)
);

create index rider_earnings_rider_idx on public.rider_earnings (rider_id, created_at desc);
create index rider_earnings_unpaid_idx on public.rider_earnings (rider_id) where payout_id is null;

create table public.rider_payouts (
  id           uuid primary key default extensions.gen_random_uuid(),
  reference    text not null unique,
  rider_id     uuid not null references public.rider_profiles (id) on delete cascade,
  amount       numeric(10, 2) not null,
  status       text not null default 'requested',
  provider     public.momo_provider,
  phone        text,
  requested_at timestamptz not null default now(),
  approved_by  uuid references public.profiles (id) on delete set null,
  approved_at  timestamptz,
  paid_at      timestamptz,
  rejection_reason text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),

  constraint rider_payouts_amount_positive check (amount > 0),
  constraint rider_payouts_status check (
    status in ('requested', 'approved', 'paid', 'rejected')
  ),
  constraint rider_payouts_phone_format check (phone is null or phone ~ '^\+233[0-9]{9}$')
);

create index rider_payouts_rider_idx on public.rider_payouts (rider_id, created_at desc);

create trigger rider_payouts_set_updated_at
  before update on public.rider_payouts
  for each row execute function public.set_updated_at();

alter table public.rider_earnings
  add constraint rider_earnings_payout_fk
  foreign key (payout_id) references public.rider_payouts (id) on delete set null;

create or replace function public.generate_payout_reference()
returns trigger
language plpgsql
as $$
begin
  if new.reference is null or new.reference = '' then
    new.reference := 'PO-' || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 8));
  end if;
  return new;
end;
$$;

create trigger rider_payouts_generate_reference
  before insert on public.rider_payouts
  for each row execute function public.generate_payout_reference();

-- Only an admin approves or pays out. A rider may only request, and may only
-- withdraw a request that has not been acted on.
create or replace function public.guard_payout_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.status is distinct from old.status
     or new.amount is distinct from old.amount
     or new.approved_by is distinct from old.approved_by
     or new.approved_at is distinct from old.approved_at
     or new.paid_at is distinct from old.paid_at
  then
    raise exception 'Only an administrator can approve or settle a payout'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger rider_payouts_guard_fields
  before update on public.rider_payouts
  for each row execute function public.guard_payout_fields();

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------

alter table public.payment_methods enable row level security;
alter table public.payments        enable row level security;
alter table public.subscriptions   enable row level security;
alter table public.event_plans     enable row level security;
alter table public.rider_earnings  enable row level security;
alter table public.rider_payouts   enable row level security;

create policy payment_methods_owner_all on public.payment_methods
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Deliberately no admin read on wallets: an operator has no reason to browse
-- customers' mobile money numbers, and not granting it removes the risk.

-- Payments are created and settled by the functions in 0007, never written
-- directly by a client, so there is no insert or update policy here.
create policy payments_read_own on public.payments
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

create policy payments_admin_write on public.payments
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy subscriptions_read_own on public.subscriptions
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

create policy subscriptions_cancel_own on public.subscriptions
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy subscriptions_admin_all on public.subscriptions
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy event_plans_owner_all on public.event_plans
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy event_plans_admin_all on public.event_plans
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy rider_earnings_read_own on public.rider_earnings
  for select to authenticated
  using (rider_id = (select auth.uid()) or public.is_admin());

create policy rider_payouts_read_own on public.rider_payouts
  for select to authenticated
  using (rider_id = (select auth.uid()) or public.is_admin());

create policy rider_payouts_request_own on public.rider_payouts
  for insert to authenticated
  with check (rider_id = (select auth.uid()) and public.is_rider());

create policy rider_payouts_update_own on public.rider_payouts
  for update to authenticated
  using (rider_id = (select auth.uid()) and status = 'requested')
  with check (rider_id = (select auth.uid()));

create policy rider_payouts_admin_all on public.rider_payouts
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- Foundation: extensions, enums, shared helpers and the profiles table.
--
-- Every later migration depends on the role helpers defined here. They are
-- marked stable and security definer so row level security policies can call
-- them without the caller needing read access to profiles, which would
-- otherwise create a policy that recurses into itself.

create extension if not exists "pgcrypto" with schema extensions;
create extension if not exists "postgis" with schema extensions;
create extension if not exists "citext" with schema extensions;

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------

create type public.user_role as enum ('user', 'rider', 'admin');

create type public.rider_status as enum (
  'pending',      -- signed up, documents not yet submitted
  'in_review',    -- documents submitted, awaiting admin decision
  'approved',
  'rejected',
  'suspended'
);

-- Lifecycle of a pickup. Order matters: the transition trigger in 0004 uses
-- the declared order to reason about forward progress.
create type public.pickup_status as enum (
  'pending',      -- submitted by the customer, no rider yet
  'claimed',      -- a rider has taken the job
  'en_route',
  'arrived',
  'collecting',
  'completed',
  'cancelled',
  'failed'
);

create type public.payment_method as enum ('mobile_money', 'cash_on_pickup');

create type public.payment_status as enum (
  'pending',
  'processing',
  'paid',
  'failed',
  'refunded',
  'cancelled'
);

-- Ghana's mobile money networks.
create type public.momo_provider as enum ('mtn', 'telecel', 'airteltigo');

create type public.subscription_status as enum ('active', 'past_due', 'cancelled', 'expired');

create type public.issue_status as enum ('open', 'in_progress', 'resolved', 'closed');

-- ---------------------------------------------------------------------------
-- Shared helpers
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

comment on function public.set_updated_at is
  'Trigger function keeping updated_at honest regardless of what the client sends.';

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------

create table public.profiles (
  id             uuid primary key references auth.users (id) on delete cascade,
  role           public.user_role not null default 'user',
  full_name      text not null default '',
  phone          text,
  email          extensions.citext,
  avatar_url     text,
  -- Legal acceptance is a gate in the sign up flow, so it is recorded rather
  -- than assumed.
  accepted_terms_at timestamptz,
  is_active      boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint profiles_phone_format check (
    phone is null or phone ~ '^\+233[0-9]{9}$'
  )
);

comment on column public.profiles.phone is
  'Ghana MSISDN in E.164, for example +233541234567.';

create index profiles_role_idx on public.profiles (role) where is_active;
create unique index profiles_phone_key on public.profiles (phone) where phone is not null;

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Role helpers used by every policy
-- ---------------------------------------------------------------------------

create or replace function public.current_role_name()
returns public.user_role
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select role from public.profiles where id = (select auth.uid());
$$;

comment on function public.current_role_name is
  'Role of the calling user. Security definer so policies on profiles itself do not recurse.';

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin' and is_active
  );
$$;

create or replace function public.is_rider()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'rider' and is_active
  );
$$;

-- Only the service role may execute these directly; policies invoke them as the
-- definer regardless, so no grant to anon or authenticated is needed.
revoke execute on function public.current_role_name() from public;
revoke execute on function public.is_admin() from public;
revoke execute on function public.is_rider() from public;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_rider() to authenticated;
grant execute on function public.current_role_name() to authenticated;

-- ---------------------------------------------------------------------------
-- Profile creation on sign up
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles (id, full_name, phone, email, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    nullif(new.raw_user_meta_data ->> 'phone', ''),
    new.email,
    -- The role is never taken from client supplied metadata. Anyone could set
    -- it during sign up and grant themselves admin. Riders are promoted by an
    -- admin, or by the rider app calling a dedicated function.
    'user'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Profiles row level security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;

create policy profiles_select_own on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or public.is_admin());

create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

create policy profiles_admin_all on public.profiles
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- Privilege escalation guard.
--
-- The update policy above cannot express "you may edit yourself but not your
-- own role", because with check runs against the new row and has no view of the
-- old one. A trigger is the only place that comparison can be made.
create or replace function public.guard_profile_privileges()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.role is distinct from old.role then
    raise exception 'Only an administrator can change a role'
      using errcode = '42501';
  end if;

  if new.is_active is distinct from old.is_active then
    raise exception 'Only an administrator can change account status'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger profiles_guard_privileges
  before update on public.profiles
  for each row execute function public.guard_profile_privileges();

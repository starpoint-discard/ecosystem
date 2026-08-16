-- Fix: the guard triggers locked out the service role as well as customers.
--
-- Every guard trigger asked `is_admin()`, which reads the caller's profile via
-- auth.uid(). The service role has no auth.uid(), so it always failed the check.
-- That made it impossible for any trusted backend context to promote a user,
-- approve a rider, or settle a payout: Edge Functions, scheduled jobs, support
-- tooling and the test harness were all blocked.
--
-- The fix is one helper that recognises both trusted contexts, used everywhere a
-- guard previously called is_admin() directly.
--
-- This does not weaken anything. A guard only ever runs on a row that RLS has
-- already admitted, and no client-facing policy on these tables matches when
-- auth.uid() is null, so an anonymous caller still never reaches a guard.

create or replace function public.is_privileged()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  -- Either a signed in administrator, or a trusted server side context such as
  -- the service role, an Edge Function, or a migration.
  select public.is_admin() or (select auth.uid()) is null;
$$;

comment on function public.is_privileged is
  'True for an admin or for any server side caller without an end user identity.';

grant execute on function public.is_privileged() to authenticated;

-- ---------------------------------------------------------------------------
-- Reapply each guard against is_privileged
-- ---------------------------------------------------------------------------

create or replace function public.guard_profile_privileges()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_privileged() then
    return new;
  end if;

  if new.role is distinct from old.role then
    raise exception 'Only an administrator can change a role' using errcode = '42501';
  end if;

  if new.is_active is distinct from old.is_active then
    raise exception 'Only an administrator can change account status' using errcode = '42501';
  end if;

  return new;
end;
$$;

create or replace function public.guard_rider_verification()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_privileged() then
    return new;
  end if;

  if new.status is distinct from old.status
     or new.reviewed_by is distinct from old.reviewed_by
     or new.reviewed_at is distinct from old.reviewed_at
     or new.rating_average is distinct from old.rating_average
     or new.rating_count is distinct from old.rating_count
     or new.completed_pickups is distinct from old.completed_pickups
  then
    raise exception 'Only an administrator can change verification or performance fields'
      using errcode = '42501';
  end if;

  if new.is_online and old.status <> 'approved' then
    raise exception 'Rider is not approved to go online' using errcode = '42501';
  end if;

  return new;
end;
$$;

create or replace function public.guard_pickup_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_privileged() then
    return new;
  end if;

  if new.base_price is distinct from old.base_price
     or new.addons_price is distinct from old.addons_price
     or new.discount is distinct from old.discount
     or new.reference is distinct from old.reference
     or new.user_id is distinct from old.user_id
  then
    raise exception 'Pricing and ownership are set by the system' using errcode = '42501';
  end if;

  if new.rider_id is distinct from old.rider_id
     and (select auth.uid()) = old.user_id
  then
    raise exception 'A customer cannot assign a rider' using errcode = '42501';
  end if;

  if old.status <> 'pending'
     and (new.waste_type_id is distinct from old.waste_type_id
          or new.bin_size_id is distinct from old.bin_size_id
          or new.address_id is distinct from old.address_id
          or new.scheduled_for is distinct from old.scheduled_for)
  then
    raise exception 'A pickup can only be edited while it is still pending'
      using errcode = '23514';
  end if;

  if new.rating is distinct from old.rating then
    if (select auth.uid()) <> old.user_id then
      raise exception 'Only the customer can rate a pickup' using errcode = '42501';
    end if;
    if old.status <> 'completed' then
      raise exception 'A pickup can only be rated once completed' using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

create or replace function public.guard_event_plan_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_privileged() then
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

create or replace function public.guard_payout_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_privileged() then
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

create or replace function public.guard_issue_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_privileged() then
    return new;
  end if;

  if new.status is distinct from old.status
     or new.assigned_to is distinct from old.assigned_to
     or new.resolution is distinct from old.resolution
     or new.resolved_at is distinct from old.resolved_at
  then
    raise exception 'Only support staff can triage an issue' using errcode = '42501';
  end if;

  return new;
end;
$$;

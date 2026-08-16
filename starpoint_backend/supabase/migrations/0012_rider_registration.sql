-- Fix: register_as_rider could never promote the applicant's role.
--
-- The function updates profiles.role from 'user' to 'rider', but the profile
-- privilege guard refuses a role change from anyone who is not an admin, and
-- security definer does not change who auth.uid() reports. So every rider
-- application failed at the last step, after already having written the rider
-- row, leaving the account half migrated.
--
-- Same fix as 0011: authorise first, then mark the remainder of the transaction
-- as a system write so the guards let the function's own updates through.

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

  -- Checked here rather than left to the table constraint so the caller gets a
  -- message naming the allowed values instead of a raw constraint violation.
  if p_vehicle_type not in ('motorcycle', 'tricycle', 'van', 'truck') then
    raise exception 'Vehicle type must be motorcycle, tricycle, van or truck'
      using errcode = '23514';
  end if;

  -- An already approved rider must not be able to reset themselves to pending
  -- by resubmitting the form.
  if exists (
    select 1 from public.rider_profiles
     where id = v_user and status in ('approved', 'suspended', 'rejected')
  ) then
    raise exception 'Your application has already been reviewed. Contact support to change it.'
      using errcode = '23514';
  end if;

  perform set_config('spd.system_write', 'on', true);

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

-- Reach for the operations console.
--
-- Four gaps, each of which stops the console doing something the database
-- otherwise already supports.

-- ---------------------------------------------------------------------------
-- 1. Live tracking is invisible to operations.
--
-- pickup_routes and trip_progress are readable only by the customer and the
-- assigned rider. That is right for a client, but it means nobody running the
-- service can see where a rider is, or why a job is late, without querying the
-- database by hand. A dispatch map cannot be built on top of this as it stands.
-- ---------------------------------------------------------------------------

create policy pickup_routes_admin_read on public.pickup_routes
  for select to authenticated
  using (public.is_admin());

create policy trip_progress_admin_read on public.trip_progress
  for select to authenticated
  using (public.is_admin());

-- ---------------------------------------------------------------------------
-- 2. Support cannot read the conversation it is being asked about.
--
-- messages is participants-only, so when a customer reports that the rider
-- never replied, the person handling it has no way to look. Read only: an
-- administrator can see a job conversation, and still cannot post into it
-- pretending to be either side.
-- ---------------------------------------------------------------------------

create policy messages_admin_read on public.messages
  for select to authenticated
  using (public.is_admin());

-- ---------------------------------------------------------------------------
-- 3. Two rider states exist in the enum and nothing can reach them.
--
-- rider_status has in_review and suspended, but review_rider only ever writes
-- approved or rejected. So a rider whose documents are being checked cannot be
-- marked as such, and a rider who has to be taken off the road can only be
-- rejected, which reads as "your application failed" and wipes the distinction
-- between never approved and approved then suspended.
--
-- This is a new function rather than another signature on review_rider.
-- Overloading it is what broke booking in 0019: "create or replace" matches on
-- signature, so a new parameter list adds a second function instead of
-- replacing the first, and PostgREST then refuses to call either. 0020 added a
-- guard against exactly that, and review_rider is left untouched here.
-- ---------------------------------------------------------------------------

create or replace function public.set_rider_status(
  p_rider_id uuid,
  p_status   public.rider_status,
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

  -- The verification guard refuses a status change from a non-privileged
  -- caller, and security definer changes privileges rather than identity, so
  -- the transaction local flag is what lets this through. Same mechanism as
  -- review_rider.
  perform set_config('spd.system_write', 'on', true);

  update public.rider_profiles
     set status = p_status,
         reviewed_by = (select auth.uid()),
         reviewed_at = now(),
         -- A reason belongs to the states that need explaining. Carrying one
         -- onto an approval would leave a stale rejection note on the record.
         rejection_reason = case
           when p_status in ('rejected', 'suspended') then p_reason
           else null
         end,
         -- Anything other than approved takes the rider off the road
         -- immediately, or a suspended rider keeps receiving jobs.
         is_online = case when p_status = 'approved' then is_online else false end
   where id = p_rider_id
  returning * into v_rider;

  perform public.write_audit_log(
    'rider.status.' || p_status::text,
    'rider_profiles', p_rider_id::text, v_before, to_jsonb(v_rider)
  );

  insert into public.notifications (user_id, title, body, category)
  values (
    p_rider_id,
    case p_status
      when 'approved'  then 'You are approved to ride'
      when 'suspended' then 'Your account has been suspended'
      when 'rejected'  then 'Application not approved'
      when 'in_review' then 'Your application is being reviewed'
      else 'Your rider status changed'
    end,
    coalesce(
      p_reason,
      case p_status
        when 'approved'  then 'You can go online and start accepting pickups.'
        when 'in_review' then 'We are checking your documents. This usually takes a day.'
        else 'Contact support if you think this is a mistake.'
      end
    ),
    'account'
  );

  return v_rider;
end;
$$;

revoke execute on function public.set_rider_status(uuid, public.rider_status, text) from public;
grant execute on function public.set_rider_status(uuid, public.rider_status, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. content_pages.version never changed.
--
-- The column exists so an app can tell that legal copy has been rewritten and
-- ask for re-acceptance, and the console's own edit button documents that
-- behaviour. Nothing ever incremented it: the only write is the body itself,
-- and no trigger touched it. So the version has been 1 since the row was
-- created and re-acceptance could never be triggered.
--
-- Bumped only when the body actually changes, so correcting a title or toggling
-- publication does not ask every user to agree to the terms again.
-- ---------------------------------------------------------------------------

create or replace function public.bump_content_version()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if new.body is distinct from old.body then
    new.version := old.version + 1;
  end if;
  return new;
end;
$$;

drop trigger if exists content_pages_bump_version on public.content_pages;
create trigger content_pages_bump_version
  before update on public.content_pages
  for each row
  execute function public.bump_content_version();

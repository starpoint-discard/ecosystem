-- The rider had no way to reach the customer.
--
-- The Figma "map/ contact" screen shows the customer's name and a call button,
-- but the profiles policy is `id = auth.uid() or is_admin()`, so a rider cannot
-- read the customer's row. That is the correct default: a rider has no business
-- browsing customers.
--
-- This is the mirror of `pickup_tracking`, which already gives the customer the
-- rider's number only while a job is live. Same rule, other direction: the
-- assigned rider gets the customer's name and number for exactly as long as
-- they are working the job, and nothing once it ends.

create or replace function public.job_details(p_pickup_id uuid)
returns table (
  pickup_id       uuid,
  reference       text,
  status          public.pickup_status,
  scheduled_for   timestamptz,
  total_price     numeric,
  payment_method  public.payment_method,
  notes           text,
  waste_type      text,
  bin_size        text,
  customer_name   text,
  customer_phone  text,
  street          text,
  locality        text,
  region          text,
  landmark        text,
  digital_address text,
  contact_name    text,
  contact_phone   text,
  pickup_lat      double precision,
  pickup_lng      double precision,
  addons          text[]
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_rider uuid := (select auth.uid());
  v_live  boolean;
begin
  select p.status in ('claimed', 'en_route', 'arrived', 'collecting')
    into v_live
    from public.pickup_requests p
   where p.id = p_pickup_id
     and (p.rider_id = v_rider or public.is_admin());

  if v_live is null then
    raise exception 'That job is not assigned to you' using errcode = '42501';
  end if;

  return query
    select p.id,
           p.reference,
           p.status,
           p.scheduled_for,
           p.total_price,
           p.payment_method,
           p.notes,
           w.name,
           b.name,
           cu.full_name,
           -- Contact details only while the work is actually happening. Once
           -- the job is done or cancelled the rider keeps the record but loses
           -- the ability to phone the customer.
           case when v_live then coalesce(a.contact_phone, cu.phone) else null end,
           a.street,
           a.locality,
           a.region,
           a.landmark,
           a.digital_address,
           a.contact_name,
           case when v_live then a.contact_phone else null end,
           extensions.ST_Y(p.location::extensions.geometry),
           extensions.ST_X(p.location::extensions.geometry),
           coalesce(
             array(
               select sa.name
                 from public.pickup_addons pa
                 join public.service_addons sa on sa.id = pa.addon_id
                where pa.pickup_id = p.id
                order by sa.sort_order
             ),
             '{}'::text[]
           )
      from public.pickup_requests p
      join public.waste_types w on w.id = p.waste_type_id
      join public.bin_sizes  b on b.id = p.bin_size_id
      join public.addresses  a on a.id = p.address_id
      join public.profiles  cu on cu.id = p.user_id
     where p.id = p_pickup_id;
end;
$$;

comment on function public.job_details is
  'Everything the assigned rider needs for one job. Contact details are withheld once the job is no longer live.';

grant execute on function public.job_details(uuid) to authenticated;

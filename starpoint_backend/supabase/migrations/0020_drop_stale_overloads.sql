-- Adding the idempotency key created an overload rather than replacing the
-- function, and PostgREST then refused to call either one.
--
-- `create or replace function` matches on the argument signature. Adding
-- `p_client_request_id`, even with a default, produces a *second* function
-- rather than replacing the first. Both then match a call that omits the new
-- argument, and PostgREST reports:
--
--   Could not choose the best candidate function between:
--     public.create_pickup(... p_photo_paths => text[]),
--     public.create_pickup(... p_photo_paths => text[], p_client_request_id => uuid)
--
-- The effect was worse than the original bug: booking failed outright rather
-- than booking twice. Dropping the previous signatures explicitly is the fix,
-- and is the step any future migration adding a parameter has to remember.

drop function if exists public.create_pickup(
  uuid, uuid, uuid, timestamptz, public.payment_method, uuid[], text, text[]
);

drop function if exists public.book_event_plan(
  text, text, timestamptz, text, text, text, timestamptz, int,
  double precision, double precision
);

-- Guard against this class of fault returning: fail loudly if either function
-- ever has more than one signature again.
do $$
declare
  v_name text;
  v_count int;
begin
  foreach v_name in array array['create_pickup', 'book_event_plan'] loop
    select count(*) into v_count
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = v_name;

    if v_count <> 1 then
      raise exception '% has % signatures; PostgREST cannot choose between overloads',
        v_name, v_count;
    end if;
  end loop;
end;
$$;

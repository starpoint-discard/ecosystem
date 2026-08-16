-- Fix: a rider could never release a job back to the pool.
--
-- The status machine deliberately allows `claimed -> pending` so a rider who
-- cannot finish a job can hand it back. The transition trigger implements that
-- by clearing rider_id, which is right.
--
-- But the update policy's `with check` only sees the new row, and demanded that
-- the caller still be the customer, the assigned rider, or an admin. After the
-- trigger clears rider_id the row satisfies none of those, so the write was
-- rejected with "new row violates row-level security policy" and the job stayed
-- stuck on a rider who had already given up on it.
--
-- The fix adds the release outcome as an explicitly allowed shape. It is narrow:
-- a rider may only produce a row that is unassigned and back to pending, and the
-- `using` clause still limits which rows they may touch at all.

drop policy if exists pickup_requests_update_participants on public.pickup_requests;

create policy pickup_requests_update_participants on public.pickup_requests
  for update to authenticated
  using (
    user_id = (select auth.uid())
    or rider_id = (select auth.uid())
    or (status = 'pending' and rider_id is null and public.is_rider())
    or public.is_admin()
  )
  with check (
    user_id = (select auth.uid())
    or rider_id = (select auth.uid())
    -- Releasing: the trigger has cleared the rider, so the row is back in the
    -- open pool and no longer names the caller.
    or (status = 'pending' and rider_id is null and public.is_rider())
    or public.is_admin()
  );

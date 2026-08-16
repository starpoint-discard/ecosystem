-- The payment sheet could never learn that a payment succeeded.
--
-- `PaymentRepository.watchPayment` subscribes to the payments row so the
-- Confirm payment sheet reacts the moment the provider settles, rather than
-- closing optimistically and telling a customer they have paid when they might
-- not have. That was the right design, but `payments` was never added to the
-- `supabase_realtime` publication.
--
-- The effect was subtle and bad: `.stream()` still returns the initial row, so
-- the sheet appeared to work. It simply never received the update. A customer
-- who approved the prompt on their handset would sit on "Waiting for approval"
-- indefinitely, and very reasonably conclude the payment had failed and try
-- again.
--
-- Realtime enforces row level security per subscriber, and payments already has
-- `payments_read_own`, so adding the table exposes nothing: a customer receives
-- only their own charges.

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and tablename = 'payments'
  ) then
    alter publication supabase_realtime add table public.payments;
  end if;
end;
$$;

-- Subscriptions activate when their payment settles, and the subscription
-- screen should reflect that without the customer pulling to refresh.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and tablename = 'subscriptions'
  ) then
    alter publication supabase_realtime add table public.subscriptions;
  end if;
end;
$$;

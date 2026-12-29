import Link from 'next/link';
import { Card, PageHeader, Table, Row, Cell, Badge, money, dateTime } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import type { PickupRow } from '@/shared/types';

export const dynamic = 'force-dynamic';

const FILTERS = [
  { key: 'active', label: 'Active' },
  { key: 'pending', label: 'Unassigned' },
  { key: 'completed', label: 'Completed' },
  { key: 'all', label: 'All' },
];

export default async function PickupsPage({
  searchParams,
}: {
  searchParams: Promise<{ filter?: string }>;
}) {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const { filter = 'active' } = await searchParams;
  const supabase = await createClient();

  let query = supabase
    .from('pickup_requests')
    .select(
      'id, reference, status, scheduled_for, total_price, payment_method, created_at, rider_id, waste_types(name), bin_sizes(name), addresses(street, locality, region), customer:profiles!pickup_requests_user_id_fkey(full_name), rider:rider_profiles!pickup_requests_rider_id_fkey(profiles!rider_profiles_id_fkey(full_name))',
    )
    .order('created_at', { ascending: false })
    .limit(200);

  if (filter === 'active') {
    query = query.in('status', ['pending', 'claimed', 'en_route', 'arrived', 'collecting']);
  } else if (filter === 'pending') {
    query = query.eq('status', 'pending').is('rider_id', null);
  } else if (filter === 'completed') {
    query = query.eq('status', 'completed');
  }

  const { data, error } = await query;
  const pickups = (data ?? []) as unknown as PickupRow[];

  return (
    <>
      <PageHeader title="Pickups" description="Every booking, newest first." />

      <nav className="mb-4 flex flex-wrap gap-2">
        {FILTERS.map((option) => (
          <a
            key={option.key}
            href={`/pickups?filter=${option.key}`}
            className={`rounded-control px-3 py-2 text-sm ${
              filter === option.key
                ? 'bg-primary font-semibold text-[var(--spd-color-background)]'
                : 'bg-surface text-text-secondary'
            }`}
          >
            {option.label}
          </a>
        ))}
      </nav>

      <Card>
        {error ? (
          <p className="py-8 text-center text-sm text-danger">
            {error.message}
          </p>
        ) : (
          <Table
            headers={[
              'Reference',
              'Customer',
              'Waste',
              'Bin',
              'Location',
              'Scheduled',
              'Rider',
              'Payment',
              'Total',
              'Status',
            ]}
            empty="Nothing matches this filter."
          >
            {pickups.map((pickup) => (
              <Row key={pickup.id}>
                <Cell>
                  <Link
                    href={`/pickups/${pickup.id}`}
                    className="font-medium text-primary underline-offset-2 hover:underline"
                  >
                    {pickup.reference}
                  </Link>
                </Cell>
                <Cell muted>{pickup.customer?.full_name ?? ''}</Cell>
                <Cell muted>{pickup.waste_types?.name ?? ''}</Cell>
                <Cell muted>{pickup.bin_sizes?.name ?? ''}</Cell>
                <Cell muted>
                  {[pickup.addresses?.locality, pickup.addresses?.region]
                    .filter(Boolean)
                    .join(', ')}
                </Cell>
                <Cell muted>{dateTime(pickup.scheduled_for)}</Cell>
                <Cell muted>{pickup.rider?.full_name ?? 'Unassigned'}</Cell>
                <Cell muted>{pickup.payment_method.replace(/_/g, ' ')}</Cell>
                <Cell>{money(pickup.total_price)}</Cell>
                <Cell>
                  <Badge value={pickup.status} />
                </Cell>
              </Row>
            ))}
          </Table>
        )}
      </Card>
    </>
  );
}

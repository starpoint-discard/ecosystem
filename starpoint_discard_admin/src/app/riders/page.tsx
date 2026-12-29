import Link from 'next/link';
import { Card, PageHeader, Table, Row, Cell, Badge, shortDate } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { ReviewRiderButtons } from '@/features/riders/ui/review-rider-buttons';
import type { RiderRow } from '@/shared/types';

export const dynamic = 'force-dynamic';

export default async function RidersPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const { data, error } = await supabase
    .from('rider_profiles')
    .select(
      'id, status, vehicle_type, vehicle_registration, licence_number, is_online, rating_average, rating_count, completed_pickups, rejection_reason, created_at, profiles!rider_profiles_id_fkey(full_name, phone, email)',
    )
    .order('created_at', { ascending: false });

  const riders = (data ?? []) as unknown as RiderRow[];
  // Applications come first: they are the only rows that need a decision, and
  // a rider cannot work until somebody makes it.
  const awaiting = riders.filter((r) => r.status === 'pending' || r.status === 'in_review');
  const rest = riders.filter((r) => r.status !== 'pending' && r.status !== 'in_review');

  return (
    <>
      <PageHeader title="Riders" description="Verification, availability and performance." />

      {error && <p className="mb-4 text-sm text-danger">{error.message}</p>}

      <Card title={`Awaiting review (${awaiting.length})`} className="mb-6">
        <Table
          headers={['Name', 'Contact', 'Vehicle', 'Licence', 'Applied', 'Decision']}
          empty="No applications waiting."
        >
          {awaiting.map((rider) => (
            <Row key={rider.id}>
              <Cell>
                  <Link
                    href={`/riders/${rider.id}`}
                    className="font-medium text-primary underline-offset-2 hover:underline"
                  >
                    {rider.profiles?.full_name ?? ''}
                  </Link>
                </Cell>
              <Cell muted>{rider.profiles?.phone ?? rider.profiles?.email ?? ''}</Cell>
              <Cell muted>
                {rider.vehicle_type}
                {rider.vehicle_registration ? ` / ${rider.vehicle_registration}` : ''}
              </Cell>
              <Cell muted>{rider.licence_number ?? ''}</Cell>
              <Cell muted>{shortDate(rider.created_at)}</Cell>
              <Cell>
                <ReviewRiderButtons riderId={rider.id} />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>

      <Card title={`All riders (${rest.length})`}>
        <Table
          headers={['Name', 'Status', 'Online', 'Vehicle', 'Completed', 'Rating', 'Decision']}
          empty="No riders yet."
        >
          {rest.map((rider) => (
            <Row key={rider.id}>
              <Cell>
                  <Link
                    href={`/riders/${rider.id}`}
                    className="font-medium text-primary underline-offset-2 hover:underline"
                  >
                    {rider.profiles?.full_name ?? ''}
                  </Link>
                </Cell>
              <Cell>
                <Badge value={rider.status} />
              </Cell>
              <Cell muted>{rider.is_online ? 'Online' : 'Offline'}</Cell>
              <Cell muted>{rider.vehicle_type}</Cell>
              <Cell muted>{rider.completed_pickups}</Cell>
              <Cell muted>
                {rider.rating_average
                  ? `${rider.rating_average} (${rider.rating_count})`
                  : 'No ratings'}
              </Cell>
              <Cell>
                <ReviewRiderButtons riderId={rider.id} currentStatus={rider.status} />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>
    </>
  );
}

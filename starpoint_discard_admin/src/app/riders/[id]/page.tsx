import { notFound } from 'next/navigation';

import {
  Badge,
  Card,
  Cell,
  PageHeader,
  Row,
  Stat,
  Table,
  dateTime,
  money,
  shortDate,
} from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { ReviewRiderButtons } from '@/features/riders/ui/review-rider-buttons';
import { RiderDocuments } from '@/features/riders/ui/rider-documents';
import type { RiderStatus } from '@/shared/types';

export const dynamic = 'force-dynamic';

type Rider = {
  id: string;
  status: RiderStatus;
  vehicle_type: string;
  vehicle_registration: string | null;
  licence_number: string | null;
  id_document_path: string | null;
  licence_document_path: string | null;
  is_online: boolean;
  last_seen_at: string | null;
  rating_average: string | null;
  rating_count: number;
  completed_pickups: number;
  reviewed_at: string | null;
  rejection_reason: string | null;
  created_at: string;
  profiles: { full_name: string; email: string | null; phone: string | null } | null;
};

/**
 * One rider, with the things an approval decision actually rests on.
 *
 * The console approved riders from a table row. `id_document_path` and
 * `licence_document_path` were never rendered anywhere, so every approval was
 * made without anybody looking at the identity document it was supposed to be
 * based on. The documents sit in a private bucket readable only by the uploader
 * and an administrator, which is exactly the right place for them, and nothing
 * ever read them.
 */
export default async function RiderDetailPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const { id } = await params;
  const supabase = await createClient();

  const [riderResult, earningsResult, payoutsResult, jobsResult] = await Promise.all([
    supabase
      .from('rider_profiles')
      .select(
        'id, status, vehicle_type, vehicle_registration, licence_number,' +
          'id_document_path, licence_document_path, is_online, last_seen_at,' +
          'rating_average, rating_count, completed_pickups, reviewed_at,' +
          'rejection_reason, created_at,' +
          'profiles!rider_profiles_id_fkey(full_name, email, phone)',
      )
      .eq('id', id)
      .maybeSingle(),
    supabase
      .from('rider_earnings')
      .select('id, gross, commission, net, created_at, payout_id, pickup_id')
      .eq('rider_id', id)
      .order('created_at', { ascending: false })
      .limit(50),
    supabase
      .from('rider_payouts')
      .select('id, reference, amount, status, requested_at, paid_at')
      .eq('rider_id', id)
      .order('requested_at', { ascending: false })
      .limit(20),
    supabase
      .from('pickup_requests')
      .select('id, reference, status, total_price, completed_at')
      .eq('rider_id', id)
      .order('created_at', { ascending: false })
      .limit(20),
  ]);

  const rider = riderResult.data as unknown as Rider | null;
  if (!rider) notFound();

  const earnings = (earningsResult.data ?? []) as Array<{
    id: string;
    gross: string;
    commission: string;
    net: string;
    created_at: string;
    payout_id: string | null;
    pickup_id: string;
  }>;

  const unpaid = earnings
    .filter((e) => !e.payout_id)
    .reduce((sum, e) => sum + Number(e.net ?? 0), 0);
  const lifetime = earnings.reduce((sum, e) => sum + Number(e.net ?? 0), 0);

  return (
    <>
      <PageHeader
        title={rider.profiles?.full_name ?? 'Rider'}
        description={`${rider.profiles?.email ?? ''} ${rider.profiles?.phone ?? ''}`.trim()}
      />

      <div className="mb-5 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Stat label="Completed" value={rider.completed_pickups} />
        <Stat
          label="Rating"
          value={rider.rating_count > 0 ? Number(rider.rating_average ?? 0).toFixed(2) : 'None'}
          hint={`${rider.rating_count} rating(s)`}
        />
        <Stat label="Owed now" value={money(unpaid)} hint="Earnings not yet in a payout" />
        <Stat label="Earned (last 50)" value={money(lifetime)} />
      </div>

      <div className="grid gap-5 lg:grid-cols-3">
        <div className="space-y-5 lg:col-span-2">
          <Card title="Decision">
            <div className="mb-4 flex flex-wrap items-center gap-3">
              <Badge value={rider.status} />
              <span className="text-sm text-text-secondary">
                {rider.is_online ? 'Online now' : 'Offline'}
              </span>
              {rider.reviewed_at && (
                <span className="text-xs text-text-tertiary">
                  Last reviewed {shortDate(rider.reviewed_at)}
                </span>
              )}
            </div>
            {rider.rejection_reason && (
              <p className="mb-4 text-sm text-warning">
                Reason on record: {rider.rejection_reason}
              </p>
            )}
            <ReviewRiderButtons riderId={rider.id} currentStatus={rider.status} />
          </Card>

          <Card title="Documents">
            <RiderDocuments
              idPath={rider.id_document_path}
              licencePath={rider.licence_document_path}
            />
          </Card>

          <Card title="Recent jobs">
            <Table
              headers={['Reference', 'Status', 'Value', 'Completed']}
              empty="No jobs yet."
            >
              {(jobsResult.data ?? []).map((job) => (
                <Row key={job.id}>
                  <Cell>{job.reference}</Cell>
                  <Cell>
                    <Badge value={job.status} />
                  </Cell>
                  <Cell muted>{money(job.total_price)}</Cell>
                  <Cell muted>{dateTime(job.completed_at)}</Cell>
                </Row>
              ))}
            </Table>
          </Card>

          <Card title="Earnings behind the payouts">
            <Table
              headers={['When', 'Gross', 'Commission', 'Net', 'Paid out']}
              empty="Nothing earned yet."
            >
              {earnings.map((earning) => (
                <Row key={earning.id}>
                  <Cell muted>{dateTime(earning.created_at)}</Cell>
                  <Cell muted>{money(earning.gross)}</Cell>
                  <Cell muted>{money(earning.commission)}</Cell>
                  <Cell>{money(earning.net)}</Cell>
                  <Cell muted>{earning.payout_id ? 'Yes' : 'Not yet'}</Cell>
                </Row>
              ))}
            </Table>
            <p className="mt-3 text-xs text-text-tertiary">
              This is what a payout is made of. The payouts list used to show an
              amount with nothing behind it, so approving one meant trusting a
              number nobody could check.
            </p>
          </Card>
        </div>

        <div className="space-y-5">
          <Card title="Vehicle">
            <dl className="space-y-3 text-sm">
              <div>
                <dt className="text-xs uppercase tracking-wide text-text-tertiary">Type</dt>
                <dd className="mt-1">{rider.vehicle_type}</dd>
              </div>
              <div>
                <dt className="text-xs uppercase tracking-wide text-text-tertiary">
                  Registration
                </dt>
                <dd className="mt-1">{rider.vehicle_registration ?? 'Not given'}</dd>
              </div>
              <div>
                <dt className="text-xs uppercase tracking-wide text-text-tertiary">Licence</dt>
                <dd className="mt-1">{rider.licence_number ?? 'Not given'}</dd>
              </div>
              <div>
                <dt className="text-xs uppercase tracking-wide text-text-tertiary">Applied</dt>
                <dd className="mt-1">{shortDate(rider.created_at)}</dd>
              </div>
            </dl>
          </Card>

          <Card title="Payouts">
            <Table headers={['Reference', 'Amount', 'Status']} empty="None requested.">
              {(payoutsResult.data ?? []).map((payout) => (
                <Row key={payout.id}>
                  <Cell>{payout.reference}</Cell>
                  <Cell muted>{money(payout.amount)}</Cell>
                  <Cell>
                    <Badge value={payout.status} />
                  </Cell>
                </Row>
              ))}
            </Table>
          </Card>
        </div>
      </div>
    </>
  );
}

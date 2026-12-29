import { notFound } from 'next/navigation';

import {
  Badge,
  Card,
  Cell,
  PageHeader,
  Row,
  Table,
  dateTime,
  money,
} from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { PickupActions } from '@/features/pickups/ui/pickup-actions';
import { parsePoint } from '@/shared/geo';

export const dynamic = 'force-dynamic';

/**
 * One pickup, in full.
 *
 * There was no detail view at all: the list showed a reference, a status and a
 * price, and everything else the operator needed to answer a question about a
 * job lived in the database only. Notes, photographs, the add-ons that were
 * actually booked, the status trail and the rating were all invisible.
 */
export default async function PickupDetailPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const { id } = await params;
  const supabase = await createClient();

  const [pickupResult, eventsResult, addonsResult, paymentsResult, ridersResult] =
    await Promise.all([
      supabase
        .from('pickup_requests')
        .select(
          'id, reference, status, scheduled_for, created_at, completed_at,' +
            'cancelled_at, cancellation_reason, notes, photo_paths, location,' +
            'base_price, addons_price, discount, total_price, payment_method,' +
            'rating, rating_comment, rider_id,' +
            'waste_types(name), bin_sizes(name),' +
            'addresses(label, street, locality, region, landmark, digital_address),' +
            'rider:rider_profiles!pickup_requests_rider_id_fkey(' +
            'profiles!rider_profiles_id_fkey(full_name, phone))',
        )
        .eq('id', id)
        .maybeSingle(),
      supabase
        .from('pickup_status_events')
        .select('id, from_status, to_status, note, created_at')
        .eq('pickup_id', id)
        .order('created_at'),
      supabase
        .from('pickup_addons')
        .select('price, service_addons(name)')
        .eq('pickup_id', id),
      supabase
        .from('payments')
        .select('id, reference, status, amount, method, paid_at, failure_reason')
        .eq('pickup_id', id)
        .order('created_at', { ascending: false }),
      supabase
        .from('rider_profiles')
        .select('id, profiles!rider_profiles_id_fkey(full_name)')
        .eq('status', 'approved')
        .limit(200),
    ]);

  const pickup = pickupResult.data as Record<string, never> | null;
  if (!pickup) notFound();

  const row = pickup as unknown as {
    id: string;
    reference: string;
    status: string;
    scheduled_for: string | null;
    created_at: string;
    completed_at: string | null;
    cancelled_at: string | null;
    cancellation_reason: string | null;
    notes: string | null;
    photo_paths: string[] | null;
    location: string | null;
    base_price: string;
    addons_price: string;
    discount: string;
    total_price: string;
    payment_method: string;
    rating: number | null;
    rating_comment: string | null;
    rider_id: string | null;
    waste_types: { name: string } | null;
    bin_sizes: { name: string } | null;
    addresses: {
      label: string;
      street: string;
      locality: string;
      region: string;
      landmark: string | null;
      digital_address: string | null;
    } | null;
    rider: { profiles: { full_name: string; phone: string | null } | null } | null;
  };

  const point = parsePoint(row.location);
  const riders = ((ridersResult.data ?? []) as unknown as Array<{
    id: string;
    profiles: { full_name: string } | null;
  }>).map((r) => ({ id: r.id, name: r.profiles?.full_name ?? r.id.slice(0, 8) }));

  return (
    <>
      <PageHeader
        title={row.reference}
        description={`Booked ${dateTime(row.created_at)}`}
      />

      <div className="grid gap-5 lg:grid-cols-3">
        <div className="space-y-5 lg:col-span-2">
          <Card title="Actions">
            <PickupActions
              pickupId={row.id}
              status={row.status}
              riderId={row.rider_id}
              discount={Number(row.discount ?? 0)}
              riders={riders}
            />
          </Card>

          <Card title="What was booked">
            <dl className="grid gap-3 sm:grid-cols-2">
              <Detail label="Status">
                <Badge value={row.status} />
              </Detail>
              <Detail label="Waste type">{row.waste_types?.name ?? ''}</Detail>
              <Detail label="Bin size">{row.bin_sizes?.name ?? ''}</Detail>
              <Detail label="Scheduled">{dateTime(row.scheduled_for)}</Detail>
              <Detail label="Payment">{row.payment_method.replace(/_/g, ' ')}</Detail>
              <Detail label="Rider">
                {row.rider?.profiles?.full_name ?? 'Unassigned'}
                {row.rider?.profiles?.phone ? ` (${row.rider.profiles.phone})` : ''}
              </Detail>
              {row.notes && <Detail label="Customer notes">{row.notes}</Detail>}
              {row.cancellation_reason && (
                <Detail label="Cancelled because">{row.cancellation_reason}</Detail>
              )}
              {row.rating != null && (
                <Detail label="Rating">
                  {row.rating} / 5 {row.rating_comment ? `- ${row.rating_comment}` : ''}
                </Detail>
              )}
            </dl>

            {(row.photo_paths?.length ?? 0) > 0 && (
              <p className="mt-4 text-xs text-text-tertiary">
                {row.photo_paths!.length} photo(s) attached, stored privately in
                the pickup-photos bucket.
              </p>
            )}
          </Card>

          <Card title="Where">
            <dl className="grid gap-3 sm:grid-cols-2">
              <Detail label="Label">{row.addresses?.label ?? ''}</Detail>
              <Detail label="Landmark">
                {row.addresses?.landmark ?? 'None given'}
              </Detail>
              <Detail label="Street">{row.addresses?.street ?? ''}</Detail>
              <Detail label="Area">
                {[row.addresses?.locality, row.addresses?.region]
                  .filter(Boolean)
                  .join(', ')}
              </Detail>
              <Detail label="Ghana Post GPS">
                {row.addresses?.digital_address ?? 'None given'}
              </Detail>
              <Detail label="Coordinates">
                {point
                  ? `${point.lat.toFixed(6)}, ${point.lng.toFixed(6)}`
                  : 'Not readable'}
              </Detail>
            </dl>
          </Card>

          <Card title="What happened">
            <Table
              headers={['When', 'From', 'To', 'Note']}
              empty="No transitions recorded."
            >
              {(eventsResult.data ?? []).map((event) => (
                <Row key={event.id}>
                  <Cell muted>{dateTime(event.created_at)}</Cell>
                  <Cell muted>{event.from_status ?? 'created'}</Cell>
                  <Cell>
                    <Badge value={event.to_status} />
                  </Cell>
                  <Cell muted>{event.note ?? ''}</Cell>
                </Row>
              ))}
            </Table>
          </Card>
        </div>

        <div className="space-y-5">
          <Card title="Money">
            <dl className="space-y-3">
              <Detail label="Base">{money(row.base_price)}</Detail>
              <Detail label="Add-ons">{money(row.addons_price)}</Detail>
              <Detail label="Discount">{money(row.discount)}</Detail>
              <Detail label="Total">
                <span className="text-lg font-bold">{money(row.total_price)}</span>
              </Detail>
            </dl>
            <p className="mt-3 text-xs text-text-tertiary">
              Base and add-on prices are computed by the database from the
              catalogue and cannot be edited here. Only the discount is ours.
            </p>
          </Card>

          <Card title="Add-ons booked">
            <Table headers={['Add-on', 'Price']} empty="None.">
              {((addonsResult.data ?? []) as unknown as Array<{
                price: string;
                service_addons: { name: string } | null;
              }>).map((addon, index) => (
                <Row key={index}>
                  <Cell>{addon.service_addons?.name ?? ''}</Cell>
                  <Cell muted>{money(addon.price)}</Cell>
                </Row>
              ))}
            </Table>
          </Card>

          <Card title="Payments">
            <Table headers={['Reference', 'Status', 'Amount']} empty="No charge yet.">
              {(paymentsResult.data ?? []).map((payment) => (
                <Row key={payment.id}>
                  <Cell>{payment.reference}</Cell>
                  <Cell>
                    <Badge value={payment.status} />
                  </Cell>
                  <Cell muted>{money(payment.amount)}</Cell>
                </Row>
              ))}
            </Table>
          </Card>
        </div>
      </div>
    </>
  );
}

function Detail({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <dt className="text-xs uppercase tracking-wide text-text-tertiary">{label}</dt>
      <dd className="mt-1 text-sm">{children}</dd>
    </div>
  );
}

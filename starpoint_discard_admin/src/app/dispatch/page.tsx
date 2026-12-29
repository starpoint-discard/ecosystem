import { Card, PageHeader, Stat } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import {
  DispatchMap,
  type DispatchPickup,
  type DispatchRider,
} from '@/features/dispatch/ui/dispatch-map';

export const dynamic = 'force-dynamic';

/** The states where a job is live and somebody may need to act on it. */
const ACTIVE = ['pending', 'claimed', 'en_route', 'arrived', 'collecting'];

export default async function DispatchPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const [pickupsResult, ridersResult] = await Promise.all([
    supabase
      .from('pickup_requests')
      .select('id, reference, status, total_price, location, scheduled_for, rider_id')
      .in('status', ACTIVE)
      .order('created_at', { ascending: false })
      .limit(300),
    supabase
      .from('rider_profiles')
      .select(
        'id, is_online, status, last_location, last_seen_at,' +
          'profiles!rider_profiles_id_fkey(full_name)',
      )
      // rider_profiles has two foreign keys to profiles, id and reviewed_by, so
      // the embed has to name the constraint or PostgREST refuses it as
      // ambiguous. That exact mistake broke the pickup list once already.
      .eq('status', 'approved')
      .limit(300),
  ]);

  const pickups = (pickupsResult.data ?? []) as DispatchPickup[];
  const riders = ((ridersResult.data ?? []) as unknown as Array<
    Omit<DispatchRider, 'name'> & { profiles: { full_name: string } | null }
  >).map((rider) => ({
    id: rider.id,
    is_online: rider.is_online,
    status: rider.status,
    last_location: rider.last_location,
    last_seen_at: rider.last_seen_at,
    name: rider.profiles?.full_name ?? null,
  }));

  const waiting = pickups.filter((p) => p.status === 'pending').length;
  const online = riders.filter((r) => r.is_online).length;
  const unplaced = pickups.filter((p) => !p.location).length;

  const error = pickupsResult.error ?? ridersResult.error;

  return (
    <>
      <PageHeader
        title="Dispatch"
        description="Where the work is, and who is near it."
      />

      <div className="mb-5 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Stat label="Live jobs" value={pickups.length} />
        <Stat
          label="Waiting for a rider"
          value={waiting}
          tone={waiting > 0 ? 'warning' : 'default'}
          hint="Nobody has claimed these yet"
        />
        <Stat label="Riders online" value={online} hint={`${riders.length} approved`} />
        <Stat
          label="No position"
          value={unplaced}
          tone={unplaced > 0 ? 'danger' : 'default'}
          hint="Cannot be shown on the map"
        />
      </div>

      <Card title="Live map">
        {error ? (
          <p className="text-sm text-danger">Could not load dispatch: {error.message}</p>
        ) : (
          <DispatchMap
            pickups={pickups}
            riders={riders}
            token={process.env.NEXT_PUBLIC_MAPBOX_TOKEN ?? ''}
          />
        )}
      </Card>
    </>
  );
}

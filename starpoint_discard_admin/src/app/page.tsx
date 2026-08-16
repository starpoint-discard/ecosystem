import { Card, PageHeader, Stat, Table, Row, Cell, Badge, money, dateTime } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import type { PickupRow } from '@/shared/types';

// Operations data changes constantly, so nothing here is cached.
export const dynamic = 'force-dynamic';

export default async function DashboardPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const today = new Date();
  const startOfDay = new Date(today.getFullYear(), today.getMonth(), today.getDate()).toISOString();

  // Counts come back as headers rather than rows, so the dashboard does not
  // download every pickup just to say how many there are.
  const [openJobs, todayJobs, completedToday, ridersOnline, pendingRiders, openIssues, recent, revenue] =
    await Promise.all([
      supabase.from('pickup_requests').select('id', { count: 'exact', head: true })
        .in('status', ['pending', 'claimed', 'en_route', 'arrived', 'collecting']),
      supabase.from('pickup_requests').select('id', { count: 'exact', head: true })
        .gte('created_at', startOfDay),
      supabase.from('pickup_requests').select('id', { count: 'exact', head: true })
        .eq('status', 'completed').gte('completed_at', startOfDay),
      supabase.from('rider_profiles').select('id', { count: 'exact', head: true })
        .eq('is_online', true).eq('status', 'approved'),
      supabase.from('rider_profiles').select('id', { count: 'exact', head: true })
        .in('status', ['pending', 'in_review']),
      supabase.from('issue_reports').select('id', { count: 'exact', head: true })
        .in('status', ['open', 'in_progress']),
      supabase.from('pickup_requests')
        .select('id, reference, status, scheduled_for, total_price, payment_method, created_at, rider_id, waste_types(name), bin_sizes(name), addresses(street, locality, region), customer:profiles!pickup_requests_user_id_fkey(full_name), rider:rider_profiles!pickup_requests_rider_id_fkey(profiles!rider_profiles_id_fkey(full_name))')
        .order('created_at', { ascending: false }).limit(8),
      supabase.from('payments').select('amount').eq('status', 'paid').gte('paid_at', startOfDay),
    ]);

  const revenueToday = (revenue.data ?? []).reduce((sum, p) => sum + Number(p.amount), 0);
  const pickups = (recent.data ?? []) as unknown as PickupRow[];

  return (
    <>
      <PageHeader
        title={`Good day, ${profile.full_name.split(' ')[0]}`}
        description="Live operations across Starpoint Discard."
      />

      <div className="mb-6 grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Stat label="Open jobs" value={openJobs.count ?? 0} hint="Not yet completed" />
        <Stat label="Booked today" value={todayJobs.count ?? 0} />
        <Stat
          label="Completed today"
          value={completedToday.count ?? 0}
          tone="success"
        />
        <Stat label="Revenue today" value={money(revenueToday)} tone="success" />
        <Stat label="Riders online" value={ridersOnline.count ?? 0} hint="Approved and available" />
        <Stat
          label="Riders awaiting review"
          value={pendingRiders.count ?? 0}
          tone={(pendingRiders.count ?? 0) > 0 ? 'warning' : 'default'}
          hint="Cannot work until approved"
        />
        <Stat
          label="Open issues"
          value={openIssues.count ?? 0}
          tone={(openIssues.count ?? 0) > 0 ? 'warning' : 'default'}
        />
      </div>

      <Card title="Latest bookings">
        <Table
          headers={['Reference', 'Customer', 'Waste', 'Scheduled', 'Rider', 'Total', 'Status']}
          empty="No pickups booked yet."
        >
          {pickups.map((pickup) => (
            <Row key={pickup.id}>
              <Cell>{pickup.reference}</Cell>
              <Cell muted>{pickup.customer?.full_name ?? ''}</Cell>
              <Cell muted>{pickup.waste_types?.name ?? ''}</Cell>
              <Cell muted>{dateTime(pickup.scheduled_for)}</Cell>
              <Cell muted>{pickup.rider?.full_name ?? 'Unassigned'}</Cell>
              <Cell>{money(pickup.total_price)}</Cell>
              <Cell><Badge value={pickup.status} /></Cell>
            </Row>
          ))}
        </Table>
      </Card>
    </>
  );
}

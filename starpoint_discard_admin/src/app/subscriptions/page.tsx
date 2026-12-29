import {
  Badge,
  Card,
  Cell,
  PageHeader,
  Row,
  Stat,
  Table,
  money,
  shortDate,
} from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';

export const dynamic = 'force-dynamic';

type SubscriptionRow = {
  id: string;
  status: string;
  price: string;
  pickups_included: number;
  pickups_used: number;
  started_at: string;
  current_period_end: string;
  auto_renew: boolean;
  profiles: { full_name: string; email: string | null } | null;
  subscription_plans: { name: string } | null;
};

/**
 * Who is subscribed, and whose subscription needs attention.
 *
 * The console had no subscriptions page at all, despite row level security
 * permitting one and the status enum carrying `past_due` and `expired` with
 * nothing to manage them. Operations could not answer "is this customer
 * subscribed", which is the first question when somebody disputes a price.
 *
 * `past_due` is the one worth watching: a subscription is created in that state
 * deliberately, because entitlement begins when the money lands rather than
 * when the button is tapped. A row sitting there is somebody who chose a plan
 * and never paid.
 */
export default async function SubscriptionsPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const { data, error } = await supabase
    .from('subscriptions')
    .select(
      'id, status, price, pickups_included, pickups_used, started_at,' +
        'current_period_end, auto_renew,' +
        'profiles(full_name, email), subscription_plans(name)',
    )
    .order('started_at', { ascending: false })
    .limit(200);

  const rows = (data ?? []) as unknown as SubscriptionRow[];
  const active = rows.filter((r) => r.status === 'active');
  const pastDue = rows.filter((r) => r.status === 'past_due');
  const recurring = active.reduce((sum, r) => sum + Number(r.price ?? 0), 0);

  return (
    <>
      <PageHeader
        title="Subscriptions"
        description="Plans customers hold, and the ones that were never paid for."
      />

      <div className="mb-5 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Stat label="Active" value={active.length} tone="success" />
        <Stat
          label="Awaiting payment"
          value={pastDue.length}
          tone={pastDue.length > 0 ? 'warning' : 'default'}
          hint="Chose a plan, never paid"
        />
        <Stat label="Recurring value" value={money(recurring)} hint="Per period, active only" />
        <Stat label="Total on record" value={rows.length} />
      </div>

      <Card title="All subscriptions">
        {error ? (
          <p className="text-sm text-danger">Could not load: {error.message}</p>
        ) : (
          <Table
            headers={[
              'Customer',
              'Plan',
              'Status',
              'Allowance',
              'Price',
              'Period ends',
              'Renews',
            ]}
            empty="Nobody has subscribed yet."
          >
            {rows.map((row) => {
              const unlimited = row.pickups_included === 0;
              return (
                <Row key={row.id}>
                  <Cell>
                    <p className="font-medium">{row.profiles?.full_name ?? 'Unnamed'}</p>
                    <p className="text-xs text-text-tertiary">{row.profiles?.email ?? ''}</p>
                  </Cell>
                  <Cell muted>{row.subscription_plans?.name ?? ''}</Cell>
                  <Cell>
                    <Badge value={row.status} />
                  </Cell>
                  <Cell muted>
                    {unlimited
                      ? 'Unlimited'
                      : `${row.pickups_used} of ${row.pickups_included} used`}
                  </Cell>
                  <Cell muted>{money(row.price)}</Cell>
                  <Cell muted>{shortDate(row.current_period_end)}</Cell>
                  <Cell muted>{row.auto_renew ? 'Yes' : 'No'}</Cell>
                </Row>
              );
            })}
          </Table>
        )}
        <p className="mt-4 text-xs text-text-tertiary">
          Subscriptions are not cancelled from here. A customer cancels their
          own, and the period they have already paid for is kept, which is the
          behaviour the database enforces.
        </p>
      </Card>
    </>
  );
}

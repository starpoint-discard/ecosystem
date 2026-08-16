import { Card, PageHeader, Stat, Table, Row, Cell, Badge, money, dateTime } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { ApprovePayoutButton } from '@/features/payments/ui/approve-payout-button';
import type { PayoutRow } from '@/shared/types';

export const dynamic = 'force-dynamic';

interface PaymentListRow {
  id: string;
  reference: string;
  status: string;
  method: string;
  amount: number;
  paid_at: string | null;
  created_at: string;
  failure_reason: string | null;
  profiles: { full_name: string } | null;
}

export default async function PaymentsPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const [payments, payouts, paidTotals] = await Promise.all([
    supabase
      .from('payments')
      .select(
        'id, reference, status, method, amount, paid_at, created_at, failure_reason, profiles!payments_user_id_fkey(full_name)',
      )
      .order('created_at', { ascending: false })
      .limit(100),
    supabase
      .from('rider_payouts')
      .select('id, reference, amount, status, provider, phone, requested_at, rider_profiles(profiles!rider_profiles_id_fkey(full_name))')
      .order('requested_at', { ascending: false })
      .limit(100),
    supabase.from('payments').select('amount').eq('status', 'paid'),
  ]);

  const rows = (payments.data ?? []) as unknown as PaymentListRow[];
  const payoutRows = (payouts.data ?? []) as unknown as PayoutRow[];

  const collected = (paidTotals.data ?? []).reduce((sum, p) => sum + Number(p.amount), 0);
  const owed = payoutRows
    .filter((p) => p.status === 'requested' || p.status === 'approved')
    .reduce((sum, p) => sum + Number(p.amount), 0);

  return (
    <>
      <PageHeader title="Payments" description="Collections and rider payouts." />

      <div className="mb-6 grid gap-4 sm:grid-cols-3">
        <Stat label="Collected all time" value={money(collected)} tone="success" />
        <Stat
          label="Payouts outstanding"
          value={money(owed)}
          tone={owed > 0 ? 'warning' : 'default'}
          hint="Requested or approved, not yet paid"
        />
        <Stat label="Net retained" value={money(collected - owed)} />
      </div>

      <Card title="Rider payouts" className="mb-6">
        <Table
          headers={['Reference', 'Rider', 'Amount', 'Wallet', 'Requested', 'Status', 'Action']}
          empty="No payout requests."
        >
          {payoutRows.map((payout) => (
            <Row key={payout.id}>
              <Cell>{payout.reference}</Cell>
              <Cell muted>{payout.rider_profiles?.profiles?.full_name ?? ''}</Cell>
              <Cell>{money(payout.amount)}</Cell>
              <Cell muted>
                {payout.provider ? `${payout.provider} ${payout.phone ?? ''}` : 'Not set'}
              </Cell>
              <Cell muted>{dateTime(payout.requested_at)}</Cell>
              <Cell>
                <Badge value={payout.status} />
              </Cell>
              <Cell>
                <ApprovePayoutButton payoutId={payout.id} status={payout.status} />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>

      <Card title="Payments">
        <Table
          headers={['Reference', 'Customer', 'Method', 'Amount', 'Status', 'Paid', 'Note']}
          empty="No payments recorded."
        >
          {rows.map((payment) => (
            <Row key={payment.id}>
              <Cell>{payment.reference}</Cell>
              <Cell muted>{payment.profiles?.full_name ?? ''}</Cell>
              <Cell muted>{payment.method.replace(/_/g, ' ')}</Cell>
              <Cell>{money(payment.amount)}</Cell>
              <Cell>
                <Badge value={payment.status} />
              </Cell>
              <Cell muted>{payment.paid_at ? dateTime(payment.paid_at) : ''}</Cell>
              <Cell muted>{payment.failure_reason ?? ''}</Cell>
            </Row>
          ))}
        </Table>
      </Card>
    </>
  );
}

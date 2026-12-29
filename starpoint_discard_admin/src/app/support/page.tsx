import { Card, PageHeader, Table, Row, Cell, Badge, dateTime } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { ResolveIssueButton } from '@/features/support/ui/resolve-issue-button';
import { QuoteEventButton } from '@/features/support/ui/quote-event-button';
import type { IssueRow } from '@/shared/types';

export const dynamic = 'force-dynamic';

export default async function SupportPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const [issues, events] = await Promise.all([
    supabase
      .from('issue_reports')
      .select(
        'id, reference, subject, body, status, resolution, created_at, profiles!issue_reports_user_id_fkey(full_name, email)',
      )
      .order('created_at', { ascending: false })
      .limit(100),
    supabase
      .from('event_plans')
      .select('id, reference, event_type, location_text, starts_at, status, quoted_price, contact_name, contact_phone')
      .order('created_at', { ascending: false })
      .limit(50),
  ]);

  const rows = (issues.data ?? []) as unknown as IssueRow[];
  // Anything still open needs a human; resolved rows are history.
  const open = rows.filter((i) => i.status === 'open' || i.status === 'in_progress');
  const closed = rows.filter((i) => i.status !== 'open' && i.status !== 'in_progress');

  return (
    <>
      <PageHeader title="Support" description="Reported issues and event plan requests." />

      <Card title={`Open issues (${open.length})`} className="mb-6">
        <Table
          headers={['Reference', 'From', 'Subject', 'Detail', 'Raised', 'Status', 'Action']}
          empty="Nothing outstanding."
        >
          {open.map((issue) => (
            <Row key={issue.id}>
              <Cell>{issue.reference}</Cell>
              <Cell muted>{issue.profiles?.full_name ?? ''}</Cell>
              <Cell muted>{issue.subject || 'No subject'}</Cell>
              <Cell muted>
                <span className="line-clamp-2 block max-w-md">{issue.body}</span>
              </Cell>
              <Cell muted>{dateTime(issue.created_at)}</Cell>
              <Cell>
                <Badge value={issue.status} />
              </Cell>
              <Cell>
                <ResolveIssueButton issueId={issue.id} status={issue.status} />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>

      <Card title="Event plan requests" className="mb-6">
        <Table
          headers={[
            'Reference',
            'Event',
            'Location',
            'Starts',
            'Contact',
            'Quote',
            'Status',
            '',
          ]}
          empty="No event requests."
        >
          {(events.data ?? []).map((event) => (
            <Row key={event.id}>
              <Cell>{event.reference}</Cell>
              <Cell muted>{event.event_type}</Cell>
              <Cell muted>{event.location_text}</Cell>
              <Cell muted>{dateTime(event.starts_at)}</Cell>
              <Cell muted>
                {event.contact_name} {event.contact_phone}
              </Cell>
              <Cell muted>
                {event.quoted_price ? `GHS ${Number(event.quoted_price).toFixed(2)}` : 'Not quoted'}
              </Cell>
              <Cell>
                <Badge value={event.status} />
              </Cell>
              <Cell>
                <QuoteEventButton
                  eventId={event.id}
                  status={event.status}
                  quotedPrice={
                    event.quoted_price == null ? null : Number(event.quoted_price)
                  }
                />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>

      <Card title={`Resolved (${closed.length})`}>
        <Table
          headers={['Reference', 'From', 'Subject', 'Resolution', 'Status']}
          empty="Nothing resolved yet."
        >
          {closed.map((issue) => (
            <Row key={issue.id}>
              <Cell>{issue.reference}</Cell>
              <Cell muted>{issue.profiles?.full_name ?? ''}</Cell>
              <Cell muted>{issue.subject || 'No subject'}</Cell>
              <Cell muted>{issue.resolution ?? ''}</Cell>
              <Cell>
                <Badge value={issue.status} />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>
    </>
  );
}

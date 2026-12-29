import { Card, Cell, PageHeader, Row, Table, dateTime } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { AuditDiff } from '@/features/audit/ui/audit-diff';
import { Pagination } from '@/shared/ui/pagination';

export const dynamic = 'force-dynamic';

const PAGE_SIZE = 50;

type AuditRow = {
  id: number;
  action: string;
  entity_type: string;
  entity_id: string | null;
  before: Record<string, unknown> | null;
  after: Record<string, unknown> | null;
  created_at: string;
  profiles: { full_name: string; email: string | null } | null;
};

/**
 * Who changed what.
 *
 * The audit log existed as twenty five rows at the bottom of the content page,
 * showing a timestamp, an actor and an action name. The `before` and `after`
 * documents, which are the only part that says what actually changed, were
 * never rendered.
 *
 * It is append only by design: there is no insert, update or delete policy on
 * the table, and a test asserts that nobody can rewrite it, administrators
 * included. So this page reads and never writes.
 */
export default async function AuditPage({
  searchParams,
}: {
  searchParams: Promise<{ page?: string; actor?: string; entity?: string }>;
}) {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const { page = '1', entity = '' } = await searchParams;
  const current = Math.max(1, Number(page) || 1);
  const from = (current - 1) * PAGE_SIZE;

  const supabase = await createClient();
  let query = supabase
    .from('admin_audit_logs')
    .select(
      'id, action, entity_type, entity_id, before, after, created_at,' +
        'profiles(full_name, email)',
      { count: 'exact' },
    )
    .order('created_at', { ascending: false })
    .range(from, from + PAGE_SIZE - 1);

  if (entity) query = query.eq('entity_type', entity);

  const { data, error, count } = await query;
  const rows = (data ?? []) as unknown as AuditRow[];

  return (
    <>
      <PageHeader
        title="Audit log"
        description="Every privileged change, with what it actually changed."
      />

      <Card
        title={count == null ? 'Entries' : `${count} entries`}
        action={
          <form className="flex gap-2">
            <select
              name="entity"
              defaultValue={entity}
              aria-label="Filter by entity"
              className="rounded-control border border-border bg-surface-sunken px-3 py-1.5 text-sm"
            >
              <option value="">All entities</option>
              <option value="rider_profiles">Riders</option>
              <option value="pickup_requests">Pickups</option>
              <option value="payments">Payments</option>
              <option value="content_pages">Content</option>
              <option value="app_settings">Settings</option>
            </select>
            <button
              type="submit"
              className="rounded-control bg-primary px-3 py-1.5 text-sm font-medium text-primary-text"
            >
              Filter
            </button>
          </form>
        }
      >
        {error ? (
          <p className="text-sm text-danger">Could not load the audit log: {error.message}</p>
        ) : (
          <>
            <Table
              headers={['When', 'Who', 'Action', 'Entity', 'What changed']}
              empty="Nothing has been recorded yet."
            >
              {rows.map((row) => (
                <Row key={row.id}>
                  <Cell muted>{dateTime(row.created_at)}</Cell>
                  <Cell>
                    <p>{row.profiles?.full_name ?? 'System'}</p>
                    <p className="text-xs text-text-tertiary">
                      {row.profiles?.email ?? ''}
                    </p>
                  </Cell>
                  <Cell>
                    <code className="text-xs">{row.action}</code>
                  </Cell>
                  <Cell muted>
                    <p>{row.entity_type}</p>
                    <p className="font-mono text-xs text-text-tertiary">
                      {row.entity_id?.slice(0, 8) ?? ''}
                    </p>
                  </Cell>
                  <Cell>
                    <AuditDiff before={row.before} after={row.after} />
                  </Cell>
                </Row>
              ))}
            </Table>

            <Pagination
              page={current}
              pageSize={PAGE_SIZE}
              total={count ?? rows.length}
            />
          </>
        )}
      </Card>
    </>
  );
}

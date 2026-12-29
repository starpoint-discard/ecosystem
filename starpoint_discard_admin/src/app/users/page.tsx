import { Card, PageHeader, Table, Row, Cell, Badge, shortDate } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { SuspendUserButton } from '@/features/users/ui/suspend-user-button';
import type { AdminProfile } from '@/shared/types';

export const dynamic = 'force-dynamic';

interface ProfileRow extends AdminProfile {
  created_at: string;
  accepted_terms_at: string | null;
}

export default async function UsersPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; role?: string }>;
}) {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const { q = '', role = 'all' } = await searchParams;
  const supabase = await createClient();

  let query = supabase
    .from('profiles')
    .select('id, role, full_name, email, phone, avatar_url, is_active, created_at, accepted_terms_at')
    .order('created_at', { ascending: false })
    .limit(200);

  if (role !== 'all') query = query.eq('role', role);
  if (q.trim()) {
    // Matching name, email and phone in one pass keeps the search box behaving
    // the way an operator expects: type whatever you have to hand.
    const term = `%${q.trim()}%`;
    query = query.or(`full_name.ilike.${term},email.ilike.${term},phone.ilike.${term}`);
  }

  const { data, error } = await query;
  const users = (data ?? []) as ProfileRow[];

  return (
    <>
      <PageHeader title="Users" description="Customers, riders and administrators." />

      <form className="mb-4 flex flex-wrap gap-2" action="/users">
        <input
          name="q"
          defaultValue={q}
          placeholder="Search name, email or phone"
          aria-label="Search users"
          className="min-w-56 flex-1 rounded-control bg-surface px-3 py-2 text-sm outline-none"
        />
        <select
          name="role"
          defaultValue={role}
          aria-label="Filter by role"
          className="rounded-control bg-surface px-3 py-2 text-sm"
        >
          <option value="all">All roles</option>
          <option value="user">Customers</option>
          <option value="rider">Riders</option>
          <option value="admin">Administrators</option>
        </select>
        <button
          type="submit"
          className="rounded-control bg-primary px-4 py-2 text-sm font-semibold text-[var(--spd-color-background)]"
        >
          Search
        </button>
      </form>

      <Card>
        {error ? (
          <p className="py-8 text-center text-sm text-danger">
            {error.message}
          </p>
        ) : (
          <Table
            headers={[
              'Name',
              'Role',
              'Email',
              'Phone',
              'Terms',
              'Active',
              'Joined',
              '',
            ]}
            empty="No accounts match that search."
          >
            {users.map((user) => (
              <Row key={user.id}>
                <Cell>{user.full_name || 'Unnamed'}</Cell>
                <Cell>
                  <Badge value={user.role} />
                </Cell>
                <Cell muted>{user.email ?? ''}</Cell>
                <Cell muted>{user.phone ?? ''}</Cell>
                <Cell muted>{user.accepted_terms_at ? 'Accepted' : 'Not yet'}</Cell>
                <Cell muted>{user.is_active ? 'Yes' : 'Suspended'}</Cell>
                <Cell muted>{shortDate(user.created_at)}</Cell>
                <Cell>
                  <SuspendUserButton
                    userId={user.id}
                    isActive={user.is_active}
                    name={user.full_name || user.email || 'this account'}
                    isSelf={user.id === profile.id}
                  />
                </Cell>
              </Row>
            ))}
          </Table>
        )}
      </Card>
    </>
  );
}

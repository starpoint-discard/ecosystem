import { Card, PageHeader } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { BroadcastForm } from '@/features/broadcast/ui/broadcast-form';

export const dynamic = 'force-dynamic';

export default async function BroadcastPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  // Head counts rather than downloading rows in order to length them.
  const [all, users, riders] = await Promise.all([
    supabase.from('profiles').select('id', { count: 'exact', head: true }).eq('is_active', true),
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .eq('is_active', true)
      .eq('role', 'user'),
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .eq('is_active', true)
      .eq('role', 'rider'),
  ]);

  return (
    <>
      <PageHeader
        title="Announcements"
        description="One message to every customer or rider. It cannot be recalled."
      />
      <Card title="Compose">
        <BroadcastForm
          counts={{
            all: all.count ?? 0,
            user: users.count ?? 0,
            rider: riders.count ?? 0,
          }}
        />
      </Card>
    </>
  );
}

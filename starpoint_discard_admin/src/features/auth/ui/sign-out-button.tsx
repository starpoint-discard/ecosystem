'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';

export function SignOutButton() {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  return (
    <button
      type="button"
      disabled={busy}
      onClick={async () => {
        setBusy(true);
        await createClient().auth.signOut();
        // refresh() re-runs the Server Components with the cleared session, so
        // the shell and the middleware agree about who is signed in.
        router.refresh();
        router.push('/sign-in');
      }}
      className="w-full rounded-[12px] border border-[var(--spd-color-danger)] px-3 py-2 text-sm text-[var(--spd-color-danger)] hover:bg-[var(--spd-color-danger)]/10 disabled:opacity-50"
    >
      {busy ? 'Signing out...' : 'Sign out'}
    </button>
  );
}

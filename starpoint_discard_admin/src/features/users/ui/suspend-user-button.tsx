'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';
import { ConfirmDialog } from '@/shared/ui/dialog';

/**
 * Suspends or restores an account.
 *
 * `is_active` was displayed on this page as "Yes" or "Suspended" and could not
 * be changed, so the console could see that an account was a problem and do
 * nothing about it. Row level security has always permitted an administrator to
 * write this column; nothing in the interface ever did.
 *
 * Suspension is not deletion. The account, its history and its payments stay;
 * the person simply cannot act. Deleting a user needs the service role and
 * stays in the command line tooling.
 */
export function SuspendUserButton({
  userId,
  isActive,
  name,
  isSelf,
}: {
  userId: string;
  isActive: boolean;
  name: string;
  isSelf: boolean;
}) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Suspending yourself logs you out of a console only an admin can re-enter.
  if (isSelf) {
    return <span className="text-xs text-text-tertiary">You</span>;
  }

  return (
    <div className="flex flex-col items-start gap-1">
      <Button
        size="sm"
        variant={isActive ? 'danger' : 'primary'}
        onClick={() => setOpen(true)}
      >
        {isActive ? 'Suspend' : 'Restore'}
      </Button>
      {error && <span className="text-xs text-danger">{error}</span>}

      <ConfirmDialog
        open={open}
        onClose={() => setOpen(false)}
        destructive={isActive}
        title={isActive ? `Suspend ${name}?` : `Restore ${name}?`}
        description={
          isActive
            ? 'They stay signed in until their token expires, then cannot sign back in. Their pickups and payments are untouched.'
            : 'They will be able to sign in and book again.'
        }
        confirmLabel={isActive ? 'Suspend' : 'Restore'}
        onConfirm={async () => {
          setError(null);
          const { error: updateError } = await createClient()
            .from('profiles')
            .update({ is_active: !isActive })
            .eq('id', userId);
          if (updateError) {
            setError(updateError.message);
            throw new Error(updateError.message);
          }
          router.refresh();
        }}
      />
    </div>
  );
}

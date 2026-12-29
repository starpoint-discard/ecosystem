'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Pencil } from 'lucide-react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';
import { PromptDialog } from '@/shared/ui/dialog';

/**
 * Changes one numeric field on a catalogue row.
 *
 * The write goes through the catalogue tables, which only an admin may update.
 * A customer attempting the same call is refused by row level security, so this
 * button is convenience rather than the security boundary.
 *
 * It used `window.prompt`, which cannot be labelled with what the number means
 * or what unit it is in, and is blocked outright in some browsers.
 */
export function EditPriceButton({
  table,
  id,
  column,
  current,
  label,
  hint,
}: {
  table: string;
  id: string;
  column: string;
  current: number;
  label: string;
  hint?: string;
}) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);

  return (
    <div className="flex flex-col gap-1">
      <Button size="sm" icon={<Pencil className="size-3" />} onClick={() => setOpen(true)}>
        Edit
      </Button>
      {error && <span className="text-xs text-danger">{error}</span>}

      <PromptDialog
        open={open}
        onClose={() => setOpen(false)}
        title={`Edit ${label}`}
        description={hint}
        label={label}
        initialValue={String(current)}
        numeric
        onSubmit={async (value) => {
          setError(null);
          const { error: updateError } = await createClient()
            .from(table)
            .update({ [column]: Number(value) })
            .eq('id', id);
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

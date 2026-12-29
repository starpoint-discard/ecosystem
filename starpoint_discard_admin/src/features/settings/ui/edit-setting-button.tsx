'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Pencil } from 'lucide-react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';
import { PromptDialog } from '@/shared/ui/dialog';

export type SettingKind = 'number' | 'rate' | 'text';

/**
 * Edits one row of `app_settings`.
 *
 * These eight keys were reachable only by writing SQL, which meant the share of
 * every job a rider keeps, the radius in which they see work, and the support
 * number printed in both apps could not be changed by the people who run the
 * service.
 *
 * Values are stored as `{"value": ...}` jsonb rather than a bare scalar, so the
 * column can hold a number, a string or later an object without a migration.
 * The shape has to be preserved exactly: writing a bare number here would make
 * every reader fail to find `.value`.
 */
export function EditSettingButton({
  settingKey,
  value,
  kind,
  label,
  description,
}: {
  settingKey: string;
  value: string | number;
  kind: SettingKind;
  label: string;
  description?: string;
}) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // A commission rate is stored as a fraction and read by people as a
  // percentage. Showing 0.2 and asking for a new one invites someone to type
  // 20 and quietly quadruple what the platform keeps.
  const shown = kind === 'rate' ? String(Number(value) * 100) : String(value);

  return (
    <div className="flex flex-col items-end gap-1">
      <Button size="sm" icon={<Pencil className="size-3" />} onClick={() => setOpen(true)}>
        Edit
      </Button>
      {error && <span className="text-xs text-danger">{error}</span>}

      <PromptDialog
        open={open}
        onClose={() => setOpen(false)}
        title={`Edit ${label}`}
        description={description}
        label={kind === 'rate' ? `${label} (percent)` : label}
        initialValue={shown}
        numeric={kind !== 'text'}
        onSubmit={async (next) => {
          setError(null);

          let parsed: string | number = next;
          if (kind === 'rate') {
            const percent = Number(next);
            if (percent < 0 || percent > 100) {
              throw new Error('A share has to be between 0 and 100 percent');
            }
            parsed = percent / 100;
          } else if (kind === 'number') {
            parsed = Number(next);
            if (parsed <= 0) throw new Error('Has to be greater than zero');
          }

          const { error: updateError } = await createClient()
            .from('app_settings')
            .update({ value: { value: parsed } })
            .eq('key', settingKey);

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

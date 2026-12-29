'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Plus, Trash2 } from 'lucide-react';

import { createClient } from '@/shared/supabase/client';
import { Button, Field, Input } from '@/shared/ui/controls';
import { ConfirmDialog, Dialog } from '@/shared/ui/dialog';

export type CatalogueTable =
  | 'waste_types'
  | 'bin_sizes'
  | 'service_addons'
  | 'subscription_plans';

/** The fields each catalogue table needs to create a usable row. */
const SHAPES: Record<
  CatalogueTable,
  { label: string; fields: Array<{ key: string; label: string; numeric?: boolean; hint?: string }> }
> = {
  waste_types: {
    label: 'waste type',
    fields: [
      { key: 'slug', label: 'Slug', hint: 'Lowercase identifier, used by both apps' },
      { key: 'name', label: 'Name' },
      { key: 'description', label: 'Description' },
      { key: 'accent_color', label: 'Accent colour', hint: 'Lowercase hex, for example #7cc6ff' },
      { key: 'base_price', label: 'Base price (GHS)', numeric: true },
    ],
  },
  bin_sizes: {
    label: 'bin size',
    fields: [
      { key: 'slug', label: 'Slug' },
      { key: 'name', label: 'Name' },
      { key: 'capacity_litres', label: 'Capacity (litres)', numeric: true },
      {
        key: 'price_multiplier',
        label: 'Price multiplier',
        numeric: true,
        hint: 'Multiplies the waste type base price',
      },
    ],
  },
  service_addons: {
    label: 'add-on',
    fields: [
      { key: 'slug', label: 'Slug' },
      { key: 'name', label: 'Name' },
      { key: 'description', label: 'Description' },
      { key: 'price', label: 'Price (GHS)', numeric: true },
    ],
  },
  subscription_plans: {
    label: 'plan',
    fields: [
      { key: 'slug', label: 'Slug' },
      { key: 'name', label: 'Name' },
      { key: 'description', label: 'Description' },
      { key: 'price', label: 'Price (GHS)', numeric: true },
      { key: 'billing_interval', label: 'Billing interval', hint: 'week, month, quarter or year' },
      {
        key: 'pickups_included',
        label: 'Pickups included',
        numeric: true,
        hint: 'Zero means unlimited',
      },
    ],
  },
};

/**
 * Adds a catalogue row.
 *
 * Every catalogue table could have exactly one numeric field edited and nothing
 * else, so a fifth waste stream, a new bin size or a new plan could not be
 * introduced from the console at all. Row level security has always allowed an
 * administrator to write these tables.
 */
export function CreateCatalogueRow({ table }: { table: CatalogueTable }) {
  const router = useRouter();
  const shape = SHAPES[table];
  const [open, setOpen] = useState(false);
  const [values, setValues] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function create() {
    setBusy(true);
    setError(null);

    const row: Record<string, unknown> = {};
    for (const field of shape.fields) {
      const raw = (values[field.key] ?? '').trim();
      if (!raw && field.numeric) {
        setBusy(false);
        setError(`${field.label} is required`);
        return;
      }
      row[field.key] = field.numeric ? Number(raw) : raw;
    }

    const { error: insertError } = await createClient().from(table).insert([row]);
    setBusy(false);
    if (insertError) {
      // The database validates slugs, hex colours and ranges, so its message is
      // more useful than anything guessed here.
      setError(insertError.message);
      return;
    }
    setValues({});
    setOpen(false);
    router.refresh();
  }

  return (
    <>
      <Button size="sm" icon={<Plus className="size-3" />} onClick={() => setOpen(true)}>
        Add
      </Button>

      <Dialog
        open={open}
        onClose={() => setOpen(false)}
        title={`Add a ${shape.label}`}
        description="Both apps read this immediately. Prices already booked are unaffected."
        footer={
          <>
            <Button variant="ghost" onClick={() => setOpen(false)} disabled={busy}>
              Cancel
            </Button>
            <Button variant="primary" loading={busy} onClick={create}>
              Add
            </Button>
          </>
        }
      >
        <div className="space-y-3">
          {shape.fields.map((field) => (
            <Field key={field.key} label={field.label} hint={field.hint}>
              <Input
                value={values[field.key] ?? ''}
                inputMode={field.numeric ? 'decimal' : undefined}
                onChange={(event) =>
                  setValues({ ...values, [field.key]: event.target.value })
                }
              />
            </Field>
          ))}
          {error && <p className="text-sm text-danger">{error}</p>}
        </div>
      </Dialog>
    </>
  );
}

/**
 * Retires a catalogue row.
 *
 * Deactivating is offered first and deleting second, because pickups reference
 * these tables with `on delete restrict`: a row that has ever been booked
 * cannot be deleted, and should not be. Setting `is_active` false hides it from
 * both apps while leaving every historical booking intact and priced.
 */
export function RetireCatalogueRow({
  table,
  id,
  name,
  isActive,
}: {
  table: CatalogueTable;
  id: string;
  name: string;
  isActive: boolean;
}) {
  const router = useRouter();
  const [confirming, setConfirming] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const supabase = createClient();

  return (
    <div className="flex flex-col items-end gap-1">
      <div className="flex gap-2">
        <Button
          size="sm"
          onClick={async () => {
            setError(null);
            const { error: updateError } = await supabase
              .from(table)
              .update({ is_active: !isActive })
              .eq('id', id);
            if (updateError) setError(updateError.message);
            else router.refresh();
          }}
        >
          {isActive ? 'Deactivate' : 'Activate'}
        </Button>
        <Button
          size="sm"
          variant="danger"
          icon={<Trash2 className="size-3" />}
          onClick={() => setConfirming(true)}
        >
          Delete
        </Button>
      </div>
      {error && <span className="text-xs text-danger">{error}</span>}

      <ConfirmDialog
        open={confirming}
        onClose={() => setConfirming(false)}
        title={`Delete ${name}?`}
        description="If anything has ever been booked against it the database will refuse, and deactivating is the right action instead."
        confirmLabel={deleting ? 'Deleting' : 'Delete'}
        onConfirm={async () => {
          setDeleting(true);
          setError(null);
          const { error: deleteError } = await supabase.from(table).delete().eq('id', id);
          setDeleting(false);
          if (deleteError) {
            setError(
              `${deleteError.message}. This row is referenced by existing bookings, so deactivate it instead.`,
            );
            throw new Error(deleteError.message);
          }
          router.refresh();
        }}
      />
    </div>
  );
}

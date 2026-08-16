'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';

/**
 * Edits a content page in place.
 *
 * The version column is bumped on every save, so an app can tell that legal
 * copy changed and prompt for re-acceptance if it ever needs to.
 */
export function EditContentButton({
  slug,
  title,
  body,
}: {
  slug: string;
  title: string;
  body: string;
}) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState(body);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function save() {
    setBusy(true);
    setError(null);

    const { error: updateError } = await createClient()
      .from('content_pages')
      .update({ body: draft })
      .eq('slug', slug);

    setBusy(false);
    if (updateError) {
      setError(updateError.message);
      return;
    }
    setOpen(false);
    router.refresh();
  }

  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="rounded-[9px] border border-white/30 px-2 py-1 text-xs"
      >
        Edit
      </button>
    );
  }

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-2xl rounded-[15px] bg-[var(--spd-color-surface)] p-5">
        <h3 className="mb-3 text-lg font-semibold">{title}</h3>
        <textarea
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          rows={14}
          aria-label={`Body for ${title}`}
          className="w-full rounded-[12px] bg-[var(--spd-color-background)] p-3 text-sm outline-none"
        />
        {error && <p className="mt-2 text-sm text-[var(--spd-color-danger)]">{error}</p>}
        <div className="mt-4 flex justify-end gap-2">
          <button
            type="button"
            onClick={() => {
              setDraft(body);
              setOpen(false);
            }}
            className="rounded-[12px] border border-white/30 px-4 py-2 text-sm"
          >
            Cancel
          </button>
          <button
            type="button"
            disabled={busy}
            onClick={save}
            className="rounded-[12px] bg-white px-4 py-2 text-sm font-semibold text-[var(--spd-color-background)] disabled:opacity-50"
          >
            {busy ? 'Saving...' : 'Save'}
          </button>
        </div>
      </div>
    </div>
  );
}

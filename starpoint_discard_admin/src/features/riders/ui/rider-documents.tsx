'use client';

import { useState } from 'react';
import { FileWarning, Eye } from 'lucide-react';

import { createClient } from '@/shared/supabase/client';
import { Button } from '@/shared/ui/controls';

/**
 * Opens a rider's identity documents.
 *
 * They live in the private `rider-documents` bucket, readable only by the
 * uploader and an administrator, which is the right place for a copy of
 * somebody's ID. The console never read them, so riders were approved without
 * anybody seeing the document the approval was supposed to rest on.
 *
 * A signed URL is minted on demand and kept short lived. Rendering the images
 * inline would mean a long lived link sitting in the page source, and these are
 * identity documents rather than decoration.
 */
export function RiderDocuments({
  idPath,
  licencePath,
}: {
  idPath: string | null;
  licencePath: string | null;
}) {
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function open(path: string) {
    setBusy(path);
    setError(null);
    const { data, error: signError } = await createClient()
      .storage.from('rider-documents')
      // Two minutes is enough to look at it and not enough to be a link worth
      // passing on.
      .createSignedUrl(path, 120);
    setBusy(null);

    if (signError || !data?.signedUrl) {
      setError(signError?.message ?? 'Could not open that document.');
      return;
    }
    window.open(data.signedUrl, '_blank', 'noopener,noreferrer');
  }

  const documents = [
    { label: 'Identity document', path: idPath },
    { label: 'Driving licence', path: licencePath },
  ];

  return (
    <div className="space-y-3">
      {documents.map(({ label, path }) => (
        <div
          key={label}
          className="flex items-center justify-between gap-4 rounded-control border border-border p-3"
        >
          <div>
            <p className="text-sm font-medium">{label}</p>
            <p className="text-xs text-text-tertiary">
              {path ? 'Uploaded' : 'Not uploaded'}
            </p>
          </div>
          {path ? (
            <Button
              size="sm"
              icon={<Eye className="size-3" />}
              loading={busy === path}
              onClick={() => open(path)}
            >
              View
            </Button>
          ) : (
            <span className="inline-flex items-center gap-1 text-xs text-warning">
              <FileWarning className="size-3" /> Missing
            </span>
          )}
        </div>
      ))}

      {error && <p className="text-sm text-danger">{error}</p>}

      {!idPath && !licencePath && (
        <p className="text-xs text-warning">
          Nothing has been uploaded. Approving on this basis means approving
          somebody whose identity has not been checked.
        </p>
      )}
    </div>
  );
}

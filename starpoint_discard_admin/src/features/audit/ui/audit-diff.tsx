'use client';

import { useState } from 'react';

import { cn } from '@/shared/ui/cn';

/**
 * What an audited change actually changed.
 *
 * The log stores a whole `before` and `after` document. Rendering both in full
 * is unreadable, and rendering neither, which is what the console did, means
 * the log records that something happened and not what. This compares them and
 * shows only the fields that moved.
 *
 * Noisy bookkeeping columns are dropped: `updated_at` differs on every single
 * write and would be the one line shown for most entries.
 */
const IGNORED = new Set(['updated_at', 'created_at']);

type Doc = Record<string, unknown> | null;

function changedKeys(before: Doc, after: Doc): string[] {
  const keys = new Set([...Object.keys(before ?? {}), ...Object.keys(after ?? {})]);
  const changed: string[] = [];
  for (const key of keys) {
    if (IGNORED.has(key)) continue;
    const a = JSON.stringify(before?.[key] ?? null);
    const b = JSON.stringify(after?.[key] ?? null);
    if (a !== b) changed.push(key);
  }
  return changed.sort();
}

function show(value: unknown): string {
  if (value === null || value === undefined) return 'none';
  if (typeof value === 'string') return value.length > 60 ? `${value.slice(0, 60)}...` : value;
  return JSON.stringify(value);
}

export function AuditDiff({ before, after }: { before: Doc; after: Doc }) {
  const [open, setOpen] = useState(false);
  const keys = changedKeys(before, after);

  if (!before && !after) {
    return <span className="text-xs text-text-tertiary">No document recorded</span>;
  }
  if (keys.length === 0) {
    return <span className="text-xs text-text-tertiary">No field changed</span>;
  }

  const shown = open ? keys : keys.slice(0, 3);

  return (
    <div className="space-y-1">
      {shown.map((key) => (
        <div key={key} className="text-xs">
          <span className="font-mono text-text-tertiary">{key}</span>{' '}
          <span className="text-danger line-through">{show(before?.[key])}</span>{' '}
          <span className="text-text-tertiary">to</span>{' '}
          <span className="text-success">{show(after?.[key])}</span>
        </div>
      ))}
      {keys.length > 3 && (
        <button
          type="button"
          onClick={() => setOpen(!open)}
          className={cn('text-xs text-primary underline-offset-2 hover:underline')}
        >
          {open ? 'Show less' : `Show ${keys.length - 3} more`}
        </button>
      )}
    </div>
  );
}

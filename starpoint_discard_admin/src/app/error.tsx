'use client';

import { useEffect } from 'react';
import { AlertTriangle } from 'lucide-react';

import { Button } from '@/shared/ui/controls';

/**
 * Whatever failed, the operator gets something to act on rather than a blank
 * page. There was no error boundary at all before, so a throw anywhere in a
 * server component rendered the framework's own stack trace in development and
 * nothing useful in production.
 */
export default function ConsoleError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  useEffect(() => {
    // Kept to the console rather than swallowed: the digest is the only way to
    // tie a production report back to a server log line.
    console.error(error);
  }, [error]);

  return (
    <div className="mx-auto max-w-lg py-16 text-center">
      <AlertTriangle className="mx-auto size-8 text-warning" aria-hidden />
      <h1 className="mt-4 text-xl font-bold">That did not load</h1>
      <p className="mt-2 text-sm text-text-secondary">
        {error.message || 'Something went wrong fetching this page.'}
      </p>
      {error.digest && (
        <p className="mt-1 font-mono text-xs text-text-tertiary">
          Reference {error.digest}
        </p>
      )}
      <div className="mt-6 flex justify-center gap-2">
        <Button variant="primary" onClick={reset}>
          Try again
        </Button>
      </div>
    </div>
  );
}

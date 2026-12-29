/**
 * Every page is force-dynamic and queries on render, so without this the
 * previous page stays on screen with no sign anything is happening.
 */
export default function Loading() {
  return (
    <div className="space-y-4 py-2" aria-busy="true" aria-live="polite">
      <div className="h-7 w-48 animate-pulse rounded-control bg-surface-raised" />
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        {Array.from({ length: 4 }, (_, i) => (
          <div key={i} className="h-24 animate-pulse rounded-card bg-surface" />
        ))}
      </div>
      <div className="h-64 animate-pulse rounded-card bg-surface" />
      <span className="sr-only">Loading</span>
    </div>
  );
}

import Link from 'next/link';

export default function NotFound() {
  return (
    <div className="mx-auto max-w-lg py-16 text-center">
      <h1 className="text-xl font-bold">That page does not exist</h1>
      <p className="mt-2 text-sm text-text-secondary">
        The record may have been deleted, or the link may be out of date.
      </p>
      <Link
        href="/"
        className="mt-6 inline-block rounded-control bg-primary px-4 py-2 text-sm font-medium text-primary-text"
      >
        Back to the dashboard
      </Link>
    </div>
  );
}

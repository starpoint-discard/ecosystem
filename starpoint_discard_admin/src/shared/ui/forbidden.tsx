import Link from 'next/link';

/**
 * Shown when a signed in account is not an administrator.
 *
 * Deliberately says nothing about what exists behind the wall, and offers the
 * one action that helps: sign in as somebody who is allowed.
 */
export function Forbidden() {
  return (
    <div className="mx-auto max-w-md text-center">
      <h1 className="text-2xl font-extrabold">Administrator access only</h1>
      <p className="mt-2 text-sm text-[var(--spd-color-text-secondary)]">
        This console is limited to Starpoint Discard operations staff.
      </p>
      <Link
        href="/sign-in"
        className="mt-6 inline-block rounded-[15px] bg-white px-5 py-3 font-bold text-[var(--spd-color-background)]"
      >
        Sign in with another account
      </Link>
    </div>
  );
}

import Link from 'next/link';
import type { ReactNode } from 'react';

import { getCurrentProfile } from '@/shared/supabase/server';
import { SignOutButton } from '@/features/auth/ui/sign-out-button';

const NAV = [
  { href: '/', label: 'Dashboard' },
  { href: '/pickups', label: 'Pickups' },
  { href: '/riders', label: 'Riders' },
  { href: '/users', label: 'Users' },
  { href: '/payments', label: 'Payments' },
  { href: '/support', label: 'Support' },
  { href: '/content', label: 'Content' },
];

/**
 * Console chrome.
 *
 * Signed out and non-admin visitors get no navigation at all, so the shell
 * never hints at pages the viewer cannot open. The database refuses their
 * queries regardless; this just avoids a menu full of dead ends.
 */
export async function AppShell({ children }: { children: ReactNode }) {
  const profile = await getCurrentProfile();
  const isAdmin = profile?.role === 'admin' && profile.is_active;

  if (!isAdmin) {
    return <main className="mx-auto max-w-3xl px-6 py-16">{children}</main>;
  }

  return (
    <div className="flex min-h-screen flex-col lg:flex-row">
      <nav className="border-b border-white/10 bg-[var(--spd-color-surface)] lg:w-60 lg:border-b-0 lg:border-r">
        <div className="p-5">
          <p className="text-lg font-extrabold">Starpoint Discard</p>
          <p className="text-xs text-[var(--spd-color-text-tertiary)]">Operations</p>
        </div>
        <ul className="flex gap-1 overflow-x-auto px-3 pb-3 lg:flex-col lg:overflow-visible">
          {NAV.map((item) => (
            <li key={item.href}>
              <Link
                href={item.href}
                className="block whitespace-nowrap rounded-[12px] px-3 py-2 text-sm text-[var(--spd-color-text-secondary)] hover:bg-white/10 hover:text-[var(--spd-color-text-primary)]"
              >
                {item.label}
              </Link>
            </li>
          ))}
        </ul>
        <div className="mt-auto hidden p-5 lg:block">
          <p className="text-sm font-medium">{profile.full_name}</p>
          <p className="mb-3 truncate text-xs text-[var(--spd-color-text-tertiary)]">
            {profile.email}
          </p>
          <SignOutButton />
        </div>
      </nav>
      <main className="flex-1 px-5 py-6 lg:px-8">{children}</main>
    </div>
  );
}

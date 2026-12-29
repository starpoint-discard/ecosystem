import type { ReactNode } from 'react';

import { getCurrentProfile } from '@/shared/supabase/server';
import { SignOutButton } from '@/features/auth/ui/sign-out-button';
import { NavLinks } from './nav-links';
import { ThemeToggle } from './theme';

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
    return (
      <main className="mx-auto max-w-3xl px-6 py-16">
        {/* The sign in screen is a screen too. Someone working at night should
            not have to get past the door before they can turn the lights
            down. */}
        <div className="mb-8 flex justify-end">
          <ThemeToggle />
        </div>
        {children}
      </main>
    );
  }

  return (
    <div className="flex min-h-screen flex-col lg:flex-row">
      <nav className="flex flex-col border-b border-divider bg-surface lg:w-60 lg:border-b-0 lg:border-r">
        <div className="flex items-center justify-between gap-3 p-5">
          <div>
            <p className="text-lg font-extrabold">Starpoint Discard</p>
            <p className="text-xs text-text-tertiary">Operations</p>
          </div>
          {/* The sign out control used to be in a footer marked hidden lg:block,
              so on a phone there was no way to sign out at all. */}
          <div className="flex items-center gap-2">
            <ThemeToggle />
            <div className="lg:hidden">
              <SignOutButton />
            </div>
          </div>
        </div>

        <NavLinks />

        <div className="mt-auto hidden p-5 lg:block">
          <p className="text-sm font-medium">{profile.full_name}</p>
          <p className="mb-3 truncate text-xs text-text-tertiary">{profile.email}</p>
          <SignOutButton />
        </div>
      </nav>
      <main className="flex-1 px-5 py-6 lg:px-8">{children}</main>
    </div>
  );
}

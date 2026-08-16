import { createServerClient } from '@supabase/ssr';
import { cookies } from 'next/headers';
import { cache } from 'react';

import type { AdminProfile } from '@/shared/types';

/**
 * Server side Supabase client bound to the request's cookies.
 *
 * Every admin query runs as the signed in operator, not as the service role, so
 * row level security applies here exactly as it does in the mobile apps. That
 * is deliberate: an admin console that bypasses RLS is an admin console whose
 * permissions are untested.
 */
export async function createClient() {
  const cookieStore = await cookies();

  return createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    {
      cookies: {
        getAll: () => cookieStore.getAll(),
        setAll: (cookiesToSet) => {
          try {
            for (const { name, value, options } of cookiesToSet) {
              cookieStore.set(name, value, options);
            }
          } catch {
            // Called from a Server Component, where cookies are read only.
            // Middleware refreshes the session, so this is safe to ignore.
          }
        },
      },
    },
  );
}

/**
 * The signed in operator's profile, or null.
 *
 * Cached per request so a page and its layout do not each pay for the same
 * lookup.
 */
export const getCurrentProfile = cache(async (): Promise<AdminProfile | null> => {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return null;

  const { data } = await supabase
    .from('profiles')
    .select('id, role, full_name, email, phone, avatar_url, is_active')
    .eq('id', user.id)
    .maybeSingle();

  return data as AdminProfile | null;
});

/**
 * Asserts the caller is an active administrator.
 *
 * Pages call this rather than checking a role themselves, so there is one
 * definition of "may use the admin console" and it cannot drift between pages.
 * The database enforces the same rule independently, so a missed call here
 * leaks nothing.
 */
export async function requireAdmin(): Promise<AdminProfile> {
  const profile = await getCurrentProfile();
  if (!profile || profile.role !== 'admin' || !profile.is_active) {
    throw new Error('FORBIDDEN');
  }
  return profile;
}

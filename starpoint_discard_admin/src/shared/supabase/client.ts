'use client';

import { createBrowserClient } from '@supabase/ssr';

/**
 * Browser Supabase client, used only where interactivity requires it: signing
 * in, and live updates. Everything readable on the server is fetched there, so
 * the browser bundle stays small and the data never round trips through a
 * client component that did not need it.
 */
export function createClient() {
  return createBrowserClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
  );
}

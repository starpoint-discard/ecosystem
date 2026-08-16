import { createServerClient } from '@supabase/ssr';
import { NextResponse, type NextRequest } from 'next/server';

/**
 * Refreshes the Supabase session on every request and gates the console.
 *
 * Next 16 renamed middleware to proxy; the behaviour is unchanged. This is the
 * only place that can refresh an expiring token before a Server Component reads
 * it, so without it an operator would be silently signed out mid session.
 *
 * The redirect here is convenience, not security. Next's own guidance is that
 * proxy should not be a full authorisation solution, and it is not one here:
 * every page re-checks the role, and row level security refuses the query
 * regardless of what this file decides.
 */
export async function proxy(request: NextRequest) {
  let response = NextResponse.next({ request });

  const supabase = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,
    {
      cookies: {
        getAll: () => request.cookies.getAll(),
        setAll: (cookiesToSet) => {
          for (const { name, value } of cookiesToSet) {
            request.cookies.set(name, value);
          }
          response = NextResponse.next({ request });
          for (const { name, value, options } of cookiesToSet) {
            response.cookies.set(name, value, options);
          }
        },
      },
    },
  );

  // getUser rather than getSession: it revalidates the token with the auth
  // server, so a revoked session is actually rejected rather than trusted
  // because a cookie still looks well formed.
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const isSignIn = request.nextUrl.pathname.startsWith('/sign-in');

  if (!user && !isSignIn) {
    const url = request.nextUrl.clone();
    url.pathname = '/sign-in';
    url.searchParams.set('next', request.nextUrl.pathname);
    return NextResponse.redirect(url);
  }

  if (user && isSignIn) {
    const url = request.nextUrl.clone();
    url.pathname = '/';
    url.search = '';
    return NextResponse.redirect(url);
  }

  return response;
}

export const config = {
  matcher: ['/((?!_next/static|_next/image|favicon.ico|.*\.(?:svg|png|jpg|jpeg|gif|webp)$).*)'],
};

'use client';

import { useRouter, useSearchParams } from 'next/navigation';
import { useState } from 'react';

import { createClient } from '@/shared/supabase/client';

export function SignInForm() {
  const router = useRouter();
  const params = useSearchParams();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);

    const supabase = createClient();
    const { data, error: signInError } = await supabase.auth.signInWithPassword({
      email: email.trim(),
      password,
    });

    if (signInError) {
      setBusy(false);
      setError(signInError.message);
      return;
    }

    // Signing in is not the same as being allowed in. A customer's credentials
    // are valid but must not open the console, so the role is checked before
    // navigating and the session is dropped if it is wrong.
    const { data: profile } = await supabase
      .from('profiles')
      .select('role, is_active')
      .eq('id', data.user.id)
      .maybeSingle();

    if (profile?.role !== 'admin' || !profile.is_active) {
      await supabase.auth.signOut();
      setBusy(false);
      setError('That account does not have administrator access.');
      return;
    }

    router.refresh();
    router.push(params.get('next') ?? '/');
  }

  return (
    <form onSubmit={submit} className="space-y-4">
      <label className="block">
        <span className="mb-1 block text-sm font-medium">Email</span>
        <input
          type="email"
          required
          autoComplete="email"
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          className="w-full rounded-[15px] bg-[var(--spd-color-surface)] px-4 py-3 outline-none"
        />
      </label>
      <label className="block">
        <span className="mb-1 block text-sm font-medium">Password</span>
        <input
          type="password"
          required
          autoComplete="current-password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          className="w-full rounded-[15px] bg-[var(--spd-color-surface)] px-4 py-3 outline-none"
        />
      </label>

      {error && (
        <p role="alert" className="text-sm text-[var(--spd-color-danger)]">
          {error}
        </p>
      )}

      <button
        type="submit"
        disabled={busy}
        className="w-full rounded-[15px] bg-white px-4 py-3 font-bold text-[var(--spd-color-background)] disabled:opacity-50"
      >
        {busy ? 'Signing in...' : 'Sign In'}
      </button>
    </form>
  );
}

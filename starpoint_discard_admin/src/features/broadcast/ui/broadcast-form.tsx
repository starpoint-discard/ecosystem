'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';
import { Send } from 'lucide-react';

import { createClient } from '@/shared/supabase/client';
import { Button, Field, Input, Select, Textarea } from '@/shared/ui/controls';
import { ConfirmDialog } from '@/shared/ui/dialog';

type Audience = 'all' | 'user' | 'rider';

/**
 * Sends one notification to many people.
 *
 * `notifications_admin_all` has always granted an administrator insert, so this
 * needed no backend work at all; there was simply no interface. The result was
 * that a service outage, a price change or a public holiday could not be
 * announced to anybody, and the `promo` category existed with nothing able to
 * produce it.
 *
 * Rows are inserted one per recipient rather than as a single broadcast record,
 * because that is the shape `notifications` has: each row carries a `read_at`,
 * and a shared row could not track who had read it.
 */
export function BroadcastForm({ counts }: { counts: Record<Audience, number> }) {
  const router = useRouter();
  const [audience, setAudience] = useState<Audience>('all');
  const [category, setCategory] = useState('general');
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [confirming, setConfirming] = useState(false);
  const [sent, setSent] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);

  const recipients = counts[audience] ?? 0;
  const ready = title.trim().length > 0 && body.trim().length > 0 && recipients > 0;

  async function send() {
    setError(null);
    const supabase = createClient();

    // Suspended accounts are excluded: somebody who cannot sign in cannot read
    // it, and counting them would overstate the reach.
    let query = supabase.from('profiles').select('id').eq('is_active', true);
    if (audience !== 'all') query = query.eq('role', audience);

    const { data, error: readError } = await query;
    if (readError) {
      setError(readError.message);
      throw new Error(readError.message);
    }

    const targets = (data ?? []) as Array<{ id: string }>;
    if (targets.length === 0) {
      setError('Nobody matches that audience.');
      throw new Error('No recipients');
    }

    // Chunked, because a single insert of several thousand rows is a request
    // large enough to be refused outright. A failure part way through reports
    // how many were already sent, since those cannot be taken back.
    const CHUNK = 500;
    for (let i = 0; i < targets.length; i += CHUNK) {
      const rows = targets.slice(i, i + CHUNK).map((person) => ({
        user_id: person.id,
        title: title.trim(),
        body: body.trim(),
        category,
      }));
      const { error: insertError } = await supabase.from('notifications').insert(rows);
      if (insertError) {
        setError(
          `Sent to ${i} of ${targets.length} before failing: ${insertError.message}`,
        );
        throw new Error(insertError.message);
      }
    }

    setSent(targets.length);
    setTitle('');
    setBody('');
    router.refresh();
  }

  return (
    <div className="max-w-xl space-y-4">
      <Field label="Audience">
        <Select
          value={audience}
          onChange={(event) => setAudience(event.target.value as Audience)}
        >
          <option value="all">Everyone ({counts.all})</option>
          <option value="user">Customers ({counts.user})</option>
          <option value="rider">Riders ({counts.rider})</option>
        </Select>
      </Field>

      <Field label="Category" hint="Decides the icon and grouping in the app.">
        <Select value={category} onChange={(event) => setCategory(event.target.value)}>
          <option value="general">General</option>
          <option value="promo">Promotion</option>
          <option value="account">Account</option>
          <option value="payment">Payment</option>
        </Select>
      </Field>

      <Field label="Title">
        <Input
          value={title}
          maxLength={80}
          placeholder="Collections paused on Friday"
          onChange={(event) => setTitle(event.target.value)}
        />
      </Field>

      <Field
        label="Message"
        hint="Goes to every recipient exactly as written. It cannot be recalled."
      >
        <Textarea
          value={body}
          maxLength={400}
          placeholder="Our teams are off for the public holiday. Bookings reopen Saturday morning."
          onChange={(event) => setBody(event.target.value)}
        />
      </Field>

      {error && <p className="text-sm text-danger">{error}</p>}
      {sent !== null && (
        <p className="text-sm text-success">Sent to {sent} people.</p>
      )}

      <Button
        variant="primary"
        icon={<Send className="size-4" />}
        disabled={!ready}
        onClick={() => setConfirming(true)}
      >
        Send to {recipients}
      </Button>

      <ConfirmDialog
        open={confirming}
        onClose={() => setConfirming(false)}
        destructive={false}
        title={`Send to ${recipients} people?`}
        description="This cannot be recalled or edited once sent."
        confirmLabel="Send"
        onConfirm={send}
      />
    </div>
  );
}

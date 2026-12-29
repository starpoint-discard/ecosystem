/**
 * The payment service.
 *
 * This is the one place in the system where server code is architecturally
 * required, and it did not exist. `settle_payment` is revoked from every client
 * and granted only to `service_role`, so nothing could mark a charge as
 * received. The customer flow was already complete and correct: the confirm
 * sheet waits on the payment row over Realtime rather than closing
 * optimistically. It simply waited forever, because nothing ever settled.
 *
 * Two routes:
 *
 *   POST /payments/initialize   the app, authenticated, starts a charge
 *   POST /payments/webhook      the provider, unauthenticated, reports the end
 *
 * Everything that decides anything lives in `webhook_core.mjs` so it can be
 * tested from the Node suite. This file is transport, environment and the two
 * database clients, and deliberately holds no logic worth testing.
 */
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { handleWebhook, minorUnits } from './webhook_core.mjs';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;
const PAYSTACK_SECRET = Deno.env.get('PAYSTACK_SECRET_KEY') ?? '';
const PROVIDER = Deno.env.get('PAYMENT_PROVIDER') ?? 'stub';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

/** Service role. This function is the only caller permitted to settle. */
const admin = () =>
  createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { persistSession: false },
  });

/** Starts a charge, called by the app with the customer's own token. */
async function initialize(request: Request) {
  const authorization = request.headers.get('Authorization');
  if (!authorization) return json({ error: 'Sign in to pay.' }, 401);

  const body = await request.json().catch(() => null);
  const paymentId = body?.payment_id as string | undefined;
  if (!paymentId) return json({ error: 'payment_id is required' }, 400);

  // Read as the caller so row level security decides whether this payment is
  // theirs. Reading as the service role here would let anybody start a charge
  // against somebody else's booking.
  const asCaller = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });

  const [{ data: payment, error }, { data: caller }] = await Promise.all([
    asCaller
      .from('payments')
      .select('id, reference, amount, currency, status')
      .eq('id', paymentId)
      .maybeSingle(),
    // Paystack puts the receipt in front of a real person, so it wants a real
    // address. Taking it from the token rather than the request body means a
    // caller cannot send somebody else's receipt to themselves.
    asCaller.auth.getUser(),
  ]);

  if (error) return json({ error: error.message }, 400);
  if (!payment) return json({ error: 'No such payment.' }, 404);

  if (payment.status !== 'pending' && payment.status !== 'processing') {
    return json({ error: `This payment is already ${payment.status}.` }, 409);
  }

  if (!(Number(payment.amount) > 0)) {
    // Nothing to charge. Checked here so `minorUnits` never has to decide what
    // a zero or absent amount means at the point of sending it onward.
    return json({ error: 'There is nothing to pay on this booking.' }, 409);
  }

  if (PROVIDER !== 'paystack' || !PAYSTACK_SECRET) {
    // Say so plainly rather than pretending a charge was started, which is how
    // a customer ends up believing they have paid.
    return json(
      {
        error: 'Payments are not switched on yet. Nothing has been charged.',
        detail: 'Set PAYMENT_PROVIDER=paystack and PAYSTACK_SECRET_KEY.',
      },
      503,
    );
  }

  const response = await fetch('https://api.paystack.co/transaction/initialize', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${PAYSTACK_SECRET}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      amount: minorUnits(payment.amount),
      currency: payment.currency,
      // The payment row's own reference, so the provider and our ledger share
      // one identifier and a replay lands on the same row.
      reference: payment.reference,
      email: caller?.user?.email,
      // The webhook reads this back. Without it an event cannot be matched to
      // a payment at all, which `classify` treats as unactionable.
      metadata: { payment_id: payment.id },
    }),
  });

  const result = await response.json().catch(() => null);
  if (!response.ok || !result?.status) {
    return json(
      { error: result?.message ?? 'The payment provider refused the charge.' },
      502,
    );
  }

  // Only now, once the provider has accepted it, is the row in flight.
  await admin()
    .from('payments')
    .update({ status: 'processing', provider: 'paystack' })
    .eq('id', payment.id)
    .eq('status', 'pending');

  return json({
    authorization_url: result.data.authorization_url,
    access_code: result.data.access_code,
    reference: payment.reference,
  });
}

/** Called by the provider. Public, so the signature is the only gate. */
async function webhook(request: Request) {
  const { status, body } = await handleWebhook({
    raw: await request.text(),
    signature: request.headers.get('x-paystack-signature'),
    secret: PAYSTACK_SECRET,
    settle: async (settlement) => {
      const { error } = await admin().rpc('settle_payment', {
        p_payment_id: settlement.paymentId,
        p_success: settlement.success,
        p_provider: 'paystack',
        p_provider_reference: settlement.reference,
        p_payload: settlement.payload,
        p_failure_reason: settlement.failureReason,
      });
      return error?.message ?? null;
    },
  });
  return json(body, status);
}

Deno.serve((request: Request) => {
  const { pathname } = new URL(request.url);
  if (request.method !== 'POST') return json({ error: 'Use POST.' }, 405);
  if (pathname.endsWith('/webhook')) return webhook(request);
  if (pathname.endsWith('/initialize')) return initialize(request);
  return json({ error: 'Not found.' }, 404);
});

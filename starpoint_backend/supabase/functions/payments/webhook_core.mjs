/**
 * The parts of the payment webhook that decide things.
 *
 * Plain JavaScript with no Deno and no Supabase import, for one reason: it then
 * runs unchanged in both the Edge runtime and `node --test`, so the signature
 * check and the event mapping are covered by the existing backend suite rather
 * than by nothing. A security gate that only runs in an environment the test
 * suite cannot reach is a gate nobody has ever seen work.
 *
 * `handleWebhook` takes `settle` as an argument instead of reaching for a
 * database client, so a test can hand it a real service-role call or a spy and
 * assert what the handler decided either way.
 */

/**
 * Paystack works in the minor unit, so GHS 25.00 is 2500.
 *
 * Rounding happens after multiplying. `Math.round(x * 100)` and
 * `Math.round(x) * 100` differ on every amount with pesewas, and sending the
 * major unit charges a hundredth of the intended amount.
 */
export function minorUnits(amount) {
  // PostgREST returns numeric as a string, so a string is expected. Anything
  // else is refused outright rather than coerced: `Number(null)` and
  // `Number('')` are both 0, so a missing amount would otherwise sail through
  // as a zero charge instead of stopping here.
  const text = typeof amount === 'number' ? String(amount) : amount;
  if (typeof text !== 'string' || text.trim() === '') {
    throw new Error(`Not a chargeable amount: ${amount}`);
  }

  const value = Number(text);
  if (!Number.isFinite(value) || value <= 0) {
    throw new Error(`Not a chargeable amount: ${amount}`);
  }
  return Math.round(value * 100);
}

/** Lowercase hex HMAC SHA512, which is the shape Paystack sends. */
export async function hexHmacSha512(secret, raw) {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-512' },
    false,
    ['sign'],
  );
  const signed = await crypto.subtle.sign('HMAC', key, encoder.encode(raw));
  return Array.from(new Uint8Array(signed))
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('');
}

/**
 * Constant time comparison of two hex strings.
 *
 * A plain `===` returns on the first differing byte, which leaks the expected
 * signature a byte at a time to anybody willing to measure the difference. That
 * is the whole reason signature comparison gets singled out from ordinary
 * string equality.
 */
export function hexEquals(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

/** True only if this body was signed with this secret. */
export async function signatureMatches({ raw, signature, secret }) {
  if (!secret || !signature) return false;
  return hexEquals(await hexHmacSha512(secret, raw), signature);
}

/**
 * What to do about one provider event.
 *
 * Only `charge.success` and `charge.failed` move money. Everything else is
 * acknowledged and dropped: returning a non 2xx for an event we do not act on
 * makes the provider retry it for hours and eventually disable the endpoint.
 */
export function classify(event) {
  const paymentId = event?.data?.metadata?.payment_id;
  if (typeof paymentId !== 'string' || paymentId.length === 0) {
    return { act: false, reason: 'no payment_id' };
  }

  const name = event?.event;
  if (name !== 'charge.success' && name !== 'charge.failed') {
    return { act: false, reason: String(name ?? 'unnamed event') };
  }

  const success = name === 'charge.success';
  return {
    act: true,
    paymentId,
    success,
    reference: event?.data?.reference ?? null,
    // Only a failure carries a reason, and `settle_payment` stores it on the
    // row, so a customer is told why rather than left on a dead screen.
    failureReason: success
      ? null
      : (event?.data?.gateway_response || 'The charge was declined.'),
  };
}

/**
 * The webhook, end to end, minus the transport.
 *
 * Settlement is idempotent in the database and providers retry, so a replay
 * cannot pay a rider twice. That is what makes returning 500 on a settlement
 * error the right answer: a retry is safe, and a dropped success is not.
 */
export async function handleWebhook({ raw, signature, secret, settle }) {
  if (!(await signatureMatches({ raw, signature, secret }))) {
    // Deliberately terse. An attacker learns nothing about why it failed.
    return { status: 401, body: { error: 'Invalid signature' } };
  }

  let event;
  try {
    event = JSON.parse(raw);
  } catch {
    return { status: 400, body: { error: 'Body is not JSON' } };
  }

  const decision = classify(event);
  if (!decision.act) {
    return { status: 200, body: { received: true, ignored: decision.reason } };
  }

  const error = await settle({
    paymentId: decision.paymentId,
    success: decision.success,
    reference: decision.reference,
    failureReason: decision.failureReason,
    payload: event,
  });

  if (error) return { status: 500, body: { error } };
  return {
    status: 200,
    body: { received: true, settled: decision.success ? 'success' : 'failure' },
  };
}

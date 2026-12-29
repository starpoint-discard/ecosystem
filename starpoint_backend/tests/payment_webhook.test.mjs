/**
 * The payment webhook.
 *
 * `settle_payment` is granted only to `service_role`, and nothing in the repo
 * held that grant, so no charge could ever be marked as received. The Edge
 * Function that closes the gap is the only public, unauthenticated entry point
 * in the whole system, and it is the one that says money arrived. So the
 * signature check is the most load bearing line of code here, and these tests
 * exist mostly to prove it cannot be walked around.
 *
 * The handler's decisions live in `webhook_core.mjs` with no Deno and no
 * Supabase import precisely so they can be exercised here, with `settle`
 * either a spy or a real service-role call against the live database.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';

import {
  classify,
  handleWebhook,
  hexEquals,
  hexHmacSha512,
  minorUnits,
  signatureMatches,
} from '../supabase/functions/payments/webhook_core.mjs';
import {
  SUPABASE_URL,
  serviceClient,
  createUser,
  createAddress,
  catalogIds,
  cleanup,
} from './helpers.mjs';

const SECRET = 'sk_test_0123456789abcdef';

/** Signs a body the way Paystack does. */
const sign = (raw, secret = SECRET) =>
  createHmac('sha512', secret).update(raw).digest('hex');

const successEvent = (paymentId, reference = 'ps_ref_1') => ({
  event: 'charge.success',
  data: {
    reference,
    amount: 2500,
    currency: 'GHS',
    gateway_response: 'Successful',
    metadata: { payment_id: paymentId },
  },
});

const failureEvent = (paymentId, response = 'Insufficient funds') => ({
  event: 'charge.failed',
  data: {
    reference: 'ps_ref_2',
    gateway_response: response,
    metadata: { payment_id: paymentId },
  },
});

describe('the amount sent to the provider', () => {
  test('is the minor unit, rounded after multiplying', () => {
    assert.equal(minorUnits(25), 2500);
    assert.equal(minorUnits('25.00'), 2500);
    assert.equal(minorUnits(25.5), 2550);
    assert.equal(minorUnits(0.1), 10);
    // Rounding before multiplying would give 2600 here, which is the mistake
    // this case exists to catch.
    assert.equal(minorUnits(25.555), 2556);
    assert.equal(minorUnits('0.01'), 1);
  });

  test('refuses anything that is not a chargeable amount', () => {
    // `Number(null)`, `Number('')` and `Number([])` are all 0, so coercing
    // first would turn a missing amount into a zero charge sent to a provider
    // rather than an error nobody can miss.
    for (const bad of [-1, 0, '0', 'abc', null, undefined, '', '  ', NaN, Infinity, [], {}, true]) {
      assert.throws(() => minorUnits(bad), `${JSON.stringify(bad)} is not chargeable`);
    }
  });
});

describe('the signature check', () => {
  test('agrees with an independent HMAC implementation', async () => {
    const raw = JSON.stringify(successEvent('abc'));
    // Node's own crypto is a separate implementation from the WebCrypto path
    // the Edge runtime takes, so this is a real cross-check rather than the
    // code agreeing with itself.
    assert.equal(await hexHmacSha512(SECRET, raw), sign(raw));
  });

  test('accepts a body signed with the secret', async () => {
    const raw = JSON.stringify(successEvent('abc'));
    assert.equal(
      await signatureMatches({ raw, signature: sign(raw), secret: SECRET }),
      true,
    );
  });

  test('rejects a body altered after signing', async () => {
    const raw = JSON.stringify(successEvent('abc'));
    const signature = sign(raw);
    const tampered = raw.replace('2500', '1');
    assert.notEqual(tampered, raw);
    assert.equal(
      await signatureMatches({ raw: tampered, signature, secret: SECRET }),
      false,
    );
  });

  test('rejects a signature made with a different secret', async () => {
    const raw = JSON.stringify(successEvent('abc'));
    assert.equal(
      await signatureMatches({
        raw,
        signature: sign(raw, 'sk_test_another_key'),
        secret: SECRET,
      }),
      false,
    );
  });

  test('rejects a missing signature', async () => {
    const raw = JSON.stringify(successEvent('abc'));
    assert.equal(
      await signatureMatches({ raw, signature: null, secret: SECRET }),
      false,
    );
    assert.equal(
      await signatureMatches({ raw, signature: '', secret: SECRET }),
      false,
    );
  });

  test('rejects everything when no secret is configured', async () => {
    // Before Paystack keys are in place the secret is an empty string. An
    // empty secret must not turn this into an endpoint that accepts an empty
    // signature, which is the worst available failure mode.
    const raw = JSON.stringify(successEvent('abc'));
    assert.equal(
      await signatureMatches({ raw, signature: '', secret: '' }),
      false,
    );
    assert.equal(
      await signatureMatches({ raw, signature: sign(raw, ''), secret: '' }),
      false,
    );
  });

  test('compares hex without short circuiting on length', () => {
    assert.equal(hexEquals('abcd', 'abcd'), true);
    assert.equal(hexEquals('abcd', 'abce'), false);
    assert.equal(hexEquals('abcd', 'abcdef'), false);
    assert.equal(hexEquals('abcd', null), false);
    assert.equal(hexEquals(undefined, undefined), false);
  });
});

describe('deciding what an event means', () => {
  test('a successful charge settles as success', () => {
    const decision = classify(successEvent('pay-1', 'ref-9'));
    assert.deepEqual(decision, {
      act: true,
      paymentId: 'pay-1',
      success: true,
      reference: 'ref-9',
      failureReason: null,
    });
  });

  test('a failed charge carries the provider reason through', () => {
    const decision = classify(failureEvent('pay-1'));
    assert.equal(decision.act, true);
    assert.equal(decision.success, false);
    assert.equal(decision.failureReason, 'Insufficient funds');
  });

  test('a failed charge with no reason still gets something sayable', () => {
    const decision = classify(failureEvent('pay-1', ''));
    assert.equal(decision.failureReason, 'The charge was declined.');
  });

  test('an event we do not act on is ignored, not failed', () => {
    for (const name of ['transfer.success', 'subscription.create', undefined]) {
      const decision = classify({
        event: name,
        data: { metadata: { payment_id: 'p' } },
      });
      assert.equal(decision.act, false, `${name} must not settle anything`);
    }
  });

  test('an event with no payment_id is ignored', () => {
    assert.equal(classify({ event: 'charge.success', data: {} }).act, false);
    assert.equal(classify({ event: 'charge.success' }).act, false);
    assert.equal(classify(null).act, false);
    assert.equal(
      classify({
        event: 'charge.success',
        data: { metadata: { payment_id: '' } },
      }).act,
      false,
    );
  });
});

describe('the handler', () => {
  /** Records every settlement it is asked to perform. */
  function spy(error = null) {
    const calls = [];
    return {
      calls,
      settle: async (settlement) => {
        calls.push(settlement);
        return error;
      },
    };
  }

  test('an unsigned request settles nothing and is told nothing', async () => {
    const { calls, settle } = spy();
    const raw = JSON.stringify(successEvent('pay-1'));

    const result = await handleWebhook({
      raw,
      signature: sign(raw, 'wrong-key'),
      secret: SECRET,
      settle,
    });

    assert.equal(result.status, 401);
    assert.equal(calls.length, 0, 'a forged event must never reach settlement');
    assert.deepEqual(result.body, { error: 'Invalid signature' });
  });

  test('a signed event settles with exactly what the provider said', async () => {
    const { calls, settle } = spy();
    const event = successEvent('pay-1', 'ref-7');
    const raw = JSON.stringify(event);

    const result = await handleWebhook({
      raw,
      signature: sign(raw),
      secret: SECRET,
      settle,
    });

    assert.equal(result.status, 200);
    assert.equal(calls.length, 1);
    assert.deepEqual(calls[0], {
      paymentId: 'pay-1',
      success: true,
      reference: 'ref-7',
      failureReason: null,
      payload: event,
    });
  });

  test('a signed event it does not act on is acknowledged', async () => {
    const { calls, settle } = spy();
    const raw = JSON.stringify({
      event: 'transfer.success',
      data: { metadata: { payment_id: 'pay-1' } },
    });

    const result = await handleWebhook({
      raw,
      signature: sign(raw),
      secret: SECRET,
      settle,
    });

    // A non 2xx here makes the provider retry for hours and then disable the
    // endpoint, taking the events we do care about with it.
    assert.equal(result.status, 200);
    assert.equal(calls.length, 0);
    assert.equal(result.body.ignored, 'transfer.success');
  });

  test('a signed body that is not JSON is refused without settling', async () => {
    const { calls, settle } = spy();
    const raw = 'not json at all';

    const result = await handleWebhook({
      raw,
      signature: sign(raw),
      secret: SECRET,
      settle,
    });

    assert.equal(result.status, 400);
    assert.equal(calls.length, 0);
  });

  test('a settlement failure asks the provider to retry', async () => {
    const { settle } = spy('the database was unreachable');
    const raw = JSON.stringify(successEvent('pay-1'));

    const result = await handleWebhook({
      raw,
      signature: sign(raw),
      secret: SECRET,
      settle,
    });

    // Settlement is idempotent, so a retry cannot double pay. Losing a success
    // is the worse outcome, so this must not be acknowledged.
    assert.equal(result.status, 500);
    assert.equal(result.body.error, 'the database was unreachable');
  });
});

let customer;
let catalog;
let address;
let wallet;

/** The settlement path the deployed function runs. */
const settle = async (settlement) => {
  const res = await serviceClient.rpc('settle_payment', {
    p_payment_id: settlement.paymentId,
    p_success: settlement.success,
    p_provider: 'paystack',
    p_provider_reference: settlement.reference,
    p_payload: settlement.payload,
    p_failure_reason: settlement.failureReason,
  });
  return res.ok ? null : JSON.stringify(res.data);
};

/** Books a pickup and starts a charge on it, as the app does. */
async function startCharge() {
  const pickup = await customer.rpc('create_pickup', {
    p_address_id: address.id,
    p_waste_type_id: catalog.wasteType.id,
    p_bin_size_id: catalog.binSize.id,
    p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
    p_payment_method: 'mobile_money',
  });
  assert.equal(pickup.status, 200, JSON.stringify(pickup.data));

  const payment = await customer.rpc('begin_payment', {
    p_pickup_id: pickup.data.id,
    p_payment_method_id: wallet.id,
  });
  assert.equal(payment.status, 200, JSON.stringify(payment.data));
  return payment.data;
}

const readPayment = async (id) => {
  const res = await serviceClient.select(
    'payments',
    `id=eq.${id}&select=status,paid_at,failure_reason,provider,provider_reference`,
  );
  return res.data[0];
};

before(async () => {
  customer = await createUser({ fullName: 'Webhook Customer' });
  catalog = await catalogIds();
  address = await createAddress(customer, { lat: 5.54, lng: -0.28 });
  const created = await customer.insert('payment_methods', {
    user_id: customer.id,
    provider: 'mtn',
    phone: '+233547499602',
    account_name: 'Webhook Customer',
    is_default: true,
  });
  assert.equal(created.status, 201, JSON.stringify(created.data));
  wallet = created.data[0];
});

after(async () => {
  await cleanup([customer]);
});

describe('against the real database', () => {
  test('a signed success marks a real payment paid', async () => {
    const payment = await startCharge();
    const raw = JSON.stringify(successEvent(payment.id, 'ps_live_1'));

    const result = await handleWebhook({
      raw,
      signature: sign(raw),
      secret: SECRET,
      settle,
    });

    assert.equal(result.status, 200, JSON.stringify(result.body));
    const row = await readPayment(payment.id);
    assert.equal(row.status, 'paid');
    assert.ok(row.paid_at);
    assert.equal(row.provider, 'paystack');
    assert.equal(row.provider_reference, 'ps_live_1');
  });

  test('a replayed delivery does not pay twice', async () => {
    const payment = await startCharge();
    const raw = JSON.stringify(successEvent(payment.id, 'ps_live_replay'));
    const signature = sign(raw);

    await handleWebhook({ raw, signature, secret: SECRET, settle });
    const first = await readPayment(payment.id);
    const second = await handleWebhook({ raw, signature, secret: SECRET, settle });
    const replayed = await readPayment(payment.id);

    assert.equal(second.status, 200);
    assert.equal(replayed.status, 'paid');
    // Providers retry. A rider must not be paid a second time because of it.
    assert.equal(replayed.paid_at, first.paid_at);
  });

  test('a signed failure records the provider reason', async () => {
    const payment = await startCharge();
    const raw = JSON.stringify(failureEvent(payment.id, 'Declined by issuer'));

    const result = await handleWebhook({
      raw,
      signature: sign(raw),
      secret: SECRET,
      settle,
    });

    assert.equal(result.status, 200, JSON.stringify(result.body));
    const row = await readPayment(payment.id);
    assert.equal(row.status, 'failed');
    assert.equal(row.failure_reason, 'Declined by issuer');
    assert.equal(row.paid_at, null);
  });

  test('a forged success leaves a real payment unpaid', async () => {
    const payment = await startCharge();
    const raw = JSON.stringify(successEvent(payment.id, 'forged'));

    const result = await handleWebhook({
      raw,
      // Anybody can reach this endpoint and the body shape is public. The only
      // thing between a stranger and a free pickup is this check.
      signature: sign(raw, 'sk_test_attacker'),
      secret: SECRET,
      settle,
    });

    assert.equal(result.status, 401);
    const row = await readPayment(payment.id);
    assert.equal(row.status, 'processing');
    assert.equal(row.paid_at, null);
  });
});

/**
 * The function as deployed.
 *
 * Everything above proves the logic. This proves the thing is actually
 * reachable at a URL, which is a separate claim and the one that was false for
 * the entire life of the project. Deploy with
 * `node scripts/functions.mjs deploy payments`.
 */
describe('the deployed function', () => {
  const url = `${SUPABASE_URL}/functions/v1/payments`;

  const call = async (path, { method = 'POST', body, headers = {} } = {}) => {
    const res = await fetch(`${url}${path}`, {
      method,
      headers: { 'Content-Type': 'application/json', ...headers },
      body,
      signal: AbortSignal.timeout(30_000),
    });
    const text = await res.text();
    return { status: res.status, body: text ? JSON.parse(text) : null };
  };

  test('is reachable and refuses an unsigned webhook', async () => {
    const raw = JSON.stringify(successEvent('whatever'));
    const res = await call('/webhook', { body: raw });

    // Public endpoint, no Supabase token involved, so this is what stands
    // between the internet and a free pickup.
    assert.equal(res.status, 401, JSON.stringify(res.body));
    assert.deepEqual(res.body, { error: 'Invalid signature' });
  });

  test('refuses a webhook signed with a secret the project does not hold', async () => {
    const payment = await startCharge();
    const raw = JSON.stringify(successEvent(payment.id, 'live_forged'));

    const res = await call('/webhook', {
      body: raw,
      headers: { 'x-paystack-signature': sign(raw) },
    });

    assert.equal(res.status, 401);
    const row = await readPayment(payment.id);
    assert.equal(row.status, 'processing', 'a real row must not have moved');
  });

  test('only answers POST, and only on its two routes', async () => {
    assert.equal((await call('/webhook', { method: 'GET' })).status, 405);
    assert.equal((await call('/anything-else')).status, 404);
  });

  test('will not start a charge for someone who is not signed in', async () => {
    const res = await call('/initialize', {
      body: JSON.stringify({ payment_id: '00000000-0000-0000-0000-000000000000' }),
    });
    assert.equal(res.status, 401);
  });

  test('will not start a charge on a payment that is not yours', async () => {
    const payment = await startCharge();
    const stranger = await createUser({ fullName: 'Not Their Payment' });

    const res = await call('/initialize', {
      body: JSON.stringify({ payment_id: payment.id }),
      headers: { Authorization: `Bearer ${stranger.token}` },
    });

    // The function reads as the caller, so row level security answers this,
    // not a hand-written ownership check that could be forgotten.
    assert.equal(res.status, 404, JSON.stringify(res.body));
    await cleanup([stranger]);
  });

  test('says plainly that payments are not switched on yet', async () => {
    const payment = await startCharge();

    const res = await call('/initialize', {
      body: JSON.stringify({ payment_id: payment.id }),
      headers: { Authorization: `Bearer ${customer.token}` },
    });

    // While PAYSTACK_SECRET_KEY is unset this is the honest answer, and the
    // customer app shows this sentence. The failure being replaced is a sheet
    // that span forever on a charge nothing could settle.
    assert.equal(res.status, 503, JSON.stringify(res.body));
    assert.match(res.body.error, /not switched on/i);
    assert.match(res.body.error, /nothing has been charged/i);

    const row = await readPayment(payment.id);
    assert.equal(row.status, 'processing');
    assert.equal(row.paid_at, null);
  });
});

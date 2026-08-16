/**
 * Payments, subscriptions, event plans and payouts.
 *
 * The Slice 5 gate. Money is the one area where a race or a replayed webhook is
 * not a cosmetic bug, so the concurrency cases carry as much weight here as the
 * happy path.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import {
  serviceClient,
  createUser,
  approveRider,
  placeRider,
  createAddress,
  catalogIds,
  cleanup,
} from './helpers.mjs';

const DANSOMAN = { lat: 5.5400, lng: -0.2800 };

let customer;
let otherCustomer;
let rider;
let admin;
let catalog;
let address;
let wallet;

async function bookPickup(method = 'mobile_money') {
  const res = await customer.rpc('create_pickup', {
    p_address_id: address.id,
    p_waste_type_id: catalog.wasteType.id,
    p_bin_size_id: catalog.binSize.id,
    p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
    p_payment_method: method,
  });
  assert.equal(res.status, 200, JSON.stringify(res.data));
  return res.data;
}

before(async () => {
  [customer, otherCustomer, rider, admin] = await Promise.all([
    createUser({ fullName: 'Kwabena Nto' }),
    createUser({ fullName: 'Ama Serwaa' }),
    createUser({ role: 'rider', fullName: 'Kojo Kay' }),
    createUser({ role: 'admin', fullName: 'Operations' }),
  ]);
  await approveRider(rider.id);
  await placeRider(rider.id, DANSOMAN.lat, DANSOMAN.lng);

  catalog = await catalogIds();
  address = await createAddress(customer, { lat: DANSOMAN.lat, lng: DANSOMAN.lng });

  const created = await customer.insert('payment_methods', {
    user_id: customer.id,
    provider: 'mtn',
    phone: '+233547499601',
    account_name: 'Kwabena Nto',
    is_default: true,
  });
  assert.equal(created.status, 201, JSON.stringify(created.data));
  wallet = created.data[0];
});

after(async () => {
  await cleanup([customer, otherCustomer, rider, admin]);
});

describe('starting a charge', () => {
  test('creates a processing payment for the pickup total', async () => {
    const pickup = await bookPickup();
    const res = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'processing');
    assert.equal(Number(res.data.amount), Number(pickup.total_price));
    assert.match(res.data.reference, /^PAY-[0-9A-F]{10}$/);
  });

  test('a double tap returns the same charge rather than billing twice', async () => {
    const pickup = await bookPickup();
    const first = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });
    const second = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });

    assert.equal(first.status, 200);
    assert.equal(second.status, 200);
    assert.equal(second.data.id, first.data.id, 'the same charge must be returned');

    const all = await serviceClient.select(
      'payments',
      `pickup_id=eq.${pickup.id}&select=id`,
    );
    assert.equal(all.data.length, 1, 'exactly one payment row');
  });

  test('two concurrent charges still produce one payment', async () => {
    const pickup = await bookPickup();
    await Promise.all([
      customer.rpc('begin_payment', { p_pickup_id: pickup.id, p_payment_method_id: wallet.id }),
      customer.rpc('begin_payment', { p_pickup_id: pickup.id, p_payment_method_id: wallet.id }),
    ]);

    const all = await serviceClient.select(
      'payments',
      `pickup_id=eq.${pickup.id}&status=in.(pending,processing,paid)&select=id`,
    );
    assert.equal(all.data.length, 1, 'a race must not double bill');
  });

  test('paying for someone else\'s pickup is refused', async () => {
    const pickup = await bookPickup();
    const res = await otherCustomer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });
    assert.ok(res.status >= 400);
  });

  test('using a wallet you do not own is refused', async () => {
    const theirWallet = await otherCustomer.insert('payment_methods', {
      user_id: otherCustomer.id,
      provider: 'telecel',
      phone: '+233201234567',
    });
    const pickup = await bookPickup();

    const res = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: theirWallet.data[0].id,
    });
    assert.ok(res.status >= 400, 'a wallet belongs to exactly one person');
  });

  test('mobile money without a wallet is refused', async () => {
    const pickup = await bookPickup();
    const res = await customer.rpc('begin_payment', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400);
  });

  test('paying for both a pickup and a subscription at once is refused', async () => {
    const pickup = await bookPickup();
    const res = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_subscription_id: pickup.id,
      p_payment_method_id: wallet.id,
    });
    assert.ok(res.status >= 400);
  });
});

describe('settling a charge', () => {
  test('a client cannot settle its own payment', async () => {
    const pickup = await bookPickup();
    const payment = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });

    // This is the whole point: if an app could call this, it could mark itself
    // paid without any money moving.
    const res = await customer.rpc('settle_payment', {
      p_payment_id: payment.data.id,
      p_success: true,
    });
    assert.ok(res.status >= 400, 'settling must be closed to clients');

    const check = await serviceClient.select(
      'payments',
      `id=eq.${payment.data.id}&select=status`,
    );
    assert.equal(check.data[0].status, 'processing', 'the status must be unchanged');
  });

  test('the payment service marks a charge paid and notifies the customer', async () => {
    const pickup = await bookPickup();
    const payment = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });

    const res = await serviceClient.rpc('settle_payment', {
      p_payment_id: payment.data.id,
      p_success: true,
      p_provider: 'stub',
      p_provider_reference: `stub_${payment.data.id}`,
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'paid');
    assert.ok(res.data.paid_at);

    const notes = await customer.select(
      'notifications',
      'category=eq.payment&order=created_at.desc&limit=5&select=title',
    );
    assert.ok(notes.data.some((n) => n.title === 'Payment received'));
  });

  test('a replayed webhook does not pay twice', async () => {
    const pickup = await bookPickup();
    const payment = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });

    const first = await serviceClient.rpc('settle_payment', {
      p_payment_id: payment.data.id, p_success: true, p_provider: 'stub',
      p_provider_reference: 'replay-me',
    });
    const second = await serviceClient.rpc('settle_payment', {
      p_payment_id: payment.data.id, p_success: true, p_provider: 'stub',
      p_provider_reference: 'replay-me',
    });

    assert.equal(first.data.status, 'paid');
    assert.equal(second.data.status, 'paid');
    // Providers retry. The second delivery must be a no-op, not a second
    // success with a fresh timestamp.
    assert.equal(second.data.paid_at, first.data.paid_at);
  });

  test('a failed charge leaves the pickup unpaid and retryable', async () => {
    const pickup = await bookPickup();
    const payment = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });

    const res = await serviceClient.rpc('settle_payment', {
      p_payment_id: payment.data.id,
      p_success: false,
      p_failure_reason: 'Insufficient funds',
    });
    assert.equal(res.data.status, 'failed');
    assert.equal(res.data.failure_reason, 'Insufficient funds');

    // A failed charge no longer occupies the live slot, so the customer can try
    // again with a different wallet.
    const retry = await customer.rpc('begin_payment', {
      p_pickup_id: pickup.id,
      p_payment_method_id: wallet.id,
    });
    assert.equal(retry.status, 200);
    assert.notEqual(retry.data.id, payment.data.id, 'a fresh attempt is created');
  });

  test('the same provider reference cannot be recorded twice', async () => {
    const [a, b] = await Promise.all([bookPickup(), bookPickup()]);
    const [pa, pb] = await Promise.all([
      customer.rpc('begin_payment', { p_pickup_id: a.id, p_payment_method_id: wallet.id }),
      customer.rpc('begin_payment', { p_pickup_id: b.id, p_payment_method_id: wallet.id }),
    ]);

    await serviceClient.rpc('settle_payment', {
      p_payment_id: pa.data.id, p_success: true,
      p_provider: 'stub', p_provider_reference: 'shared-ref',
    });
    const clash = await serviceClient.rpc('settle_payment', {
      p_payment_id: pb.data.id, p_success: true,
      p_provider: 'stub', p_provider_reference: 'shared-ref',
    });
    assert.ok(clash.status >= 400, 'one provider charge settles one payment');
  });
});

describe('cash on pickup', () => {
  test('completion settles the cash payment automatically', async () => {
    const pickup = await bookPickup('cash_on_pickup');
    await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    for (const status of ['en_route', 'arrived', 'collecting']) {
      await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status });
    }
    await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });

    const payments = await serviceClient.select(
      'payments',
      `pickup_id=eq.${pickup.id}&select=status,method,amount`,
    );
    assert.equal(payments.data.length, 1);
    assert.equal(payments.data[0].status, 'paid');
    assert.equal(payments.data[0].method, 'cash_on_pickup');
    assert.equal(Number(payments.data[0].amount), Number(pickup.total_price));
  });
});

describe('subscriptions', () => {
  async function planId() {
    const plans = await serviceClient.select(
      'subscription_plans',
      'slug=eq.basic&select=id,price,pickups_included',
    );
    return plans.data[0];
  }

  test('subscribing starts past due, not active', async () => {
    const plan = await planId();
    const res = await otherCustomer.rpc('subscribe', { p_plan_id: plan.id });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    // Entitlement begins when the money lands, not when the button is tapped.
    assert.equal(res.data.status, 'past_due');
    assert.equal(Number(res.data.price), Number(plan.price));
  });

  test('paying activates it and sets the period', async () => {
    const subscription = await serviceClient.select(
      'subscriptions',
      `user_id=eq.${otherCustomer.id}&select=id`,
    );
    const payment = await otherCustomer.rpc('begin_payment', {
      p_subscription_id: subscription.data[0].id,
      p_payment_method_id: (await otherCustomer.select(
        'payment_methods', 'select=id&limit=1')).data[0].id,
    });
    assert.equal(payment.status, 200, JSON.stringify(payment.data));

    const settled = await serviceClient.rpc('settle_payment', {
      p_payment_id: payment.data.id, p_success: true, p_provider: 'stub',
    });
    assert.equal(settled.data.status, 'paid');

    const after = await serviceClient.select(
      'subscriptions',
      `id=eq.${subscription.data[0].id}&select=status,current_period_end`,
    );
    assert.equal(after.data[0].status, 'active');
    assert.ok(new Date(after.data[0].current_period_end) > new Date());
  });

  test('a second active subscription is refused', async () => {
    const plan = await planId();
    const res = await otherCustomer.rpc('subscribe', { p_plan_id: plan.id });
    assert.ok(res.status >= 400, 'one live subscription per customer');
  });

  test('an active subscription covers the base price of a pickup', async () => {
    const theirAddress = await createAddress(otherCustomer, {
      lat: DANSOMAN.lat, lng: DANSOMAN.lng, isDefault: false,
    });
    const res = await otherCustomer.rpc('create_pickup', {
      p_address_id: theirAddress.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));

    assert.ok(Number(res.data.discount) > 0, 'the subscription should discount the booking');
    assert.equal(Number(res.data.discount), Number(res.data.base_price));

    const usage = await serviceClient.select(
      'subscriptions',
      `user_id=eq.${otherCustomer.id}&status=eq.active&select=pickups_used`,
    );
    assert.ok(Number(usage.data[0].pickups_used) >= 1, 'the allowance should be consumed');
  });

  test('cancelling a pickup hands the allowance back', async () => {
    const before = await serviceClient.select(
      'subscriptions',
      `user_id=eq.${otherCustomer.id}&status=eq.active&select=pickups_used`,
    );
    const theirAddress = await createAddress(otherCustomer, {
      lat: DANSOMAN.lat, lng: DANSOMAN.lng, isDefault: false,
    });
    const booked = await otherCustomer.rpc('create_pickup', {
      p_address_id: theirAddress.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    await otherCustomer.rpc('cancel_pickup', { p_pickup_id: booked.data.id });

    const after = await serviceClient.select(
      'subscriptions',
      `user_id=eq.${otherCustomer.id}&status=eq.active&select=pickups_used`,
    );
    assert.equal(
      Number(after.data[0].pickups_used),
      Number(before.data[0].pickups_used),
      'a cancelled pickup should not consume the allowance',
    );
  });

  test('cancelling keeps the period already paid for', async () => {
    const subscription = await serviceClient.select(
      'subscriptions',
      `user_id=eq.${otherCustomer.id}&status=eq.active&select=id,current_period_end`,
    );
    const res = await otherCustomer.rpc('cancel_subscription', {
      p_subscription_id: subscription.data[0].id,
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'cancelled');
    assert.equal(res.data.auto_renew, false);
    assert.equal(res.data.current_period_end, subscription.data[0].current_period_end);
  });

  test('cancelling someone else\'s subscription is refused', async () => {
    const plan = await planId();
    await customer.rpc('subscribe', { p_plan_id: plan.id });
    const mine = await serviceClient.select(
      'subscriptions',
      `user_id=eq.${customer.id}&select=id&limit=1`,
    );
    const res = await otherCustomer.rpc('cancel_subscription', {
      p_subscription_id: mine.data[0].id,
    });
    assert.ok(res.status >= 400);
  });
});

describe('event plans', () => {
  test('booking records the request and confirms it', async () => {
    const res = await customer.rpc('book_event_plan', {
      p_event_type: 'Wedding reception',
      p_location_text: 'Dansoman, Loso Park',
      p_starts_at: new Date(Date.now() + 7 * 86400_000).toISOString(),
      p_contact_name: 'Kwabena Nto',
      p_contact_phone: '+233547499601',
      p_attendees: 250,
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'requested');
    assert.equal(res.data.quoted_price, null, 'a quote comes from an admin');
    assert.match(res.data.reference, /^EVT-[0-9A-F]{6}$/);
  });

  test('an event in the past is refused', async () => {
    const res = await customer.rpc('book_event_plan', {
      p_event_type: 'Yesterday party',
      p_location_text: 'Accra',
      p_starts_at: new Date(Date.now() - 86400_000).toISOString(),
      p_contact_name: 'Kwabena',
      p_contact_phone: '+233547499601',
    });
    assert.ok(res.status >= 400);
  });

  test('a badly formed contact number is refused', async () => {
    const res = await customer.rpc('book_event_plan', {
      p_event_type: 'Conference',
      p_location_text: 'Accra',
      p_starts_at: new Date(Date.now() + 86400_000).toISOString(),
      p_contact_name: 'Kwabena',
      p_contact_phone: '0547499601',
    });
    assert.ok(res.status >= 400);
  });

  test('a customer cannot quote their own event', async () => {
    const created = await customer.rpc('book_event_plan', {
      p_event_type: 'Festival',
      p_location_text: 'Accra',
      p_starts_at: new Date(Date.now() + 86400_000).toISOString(),
      p_contact_name: 'Kwabena',
      p_contact_phone: '+233547499601',
    });
    const res = await customer.update('event_plans', `id=eq.${created.data.id}`, {
      quoted_price: 1,
      status: 'confirmed',
    });
    assert.ok(res.status >= 400 || res.data?.length === 0);
  });

  test('an admin can quote it', async () => {
    const created = await customer.rpc('book_event_plan', {
      p_event_type: 'Corporate day',
      p_location_text: 'Accra',
      p_starts_at: new Date(Date.now() + 86400_000).toISOString(),
      p_contact_name: 'Kwabena',
      p_contact_phone: '+233547499601',
    });
    const res = await admin.update('event_plans', `id=eq.${created.data.id}`, {
      quoted_price: 1500,
      status: 'quoted',
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(Number(res.data[0].quoted_price), 1500);
  });

  test('another customer cannot see it', async () => {
    const res = await otherCustomer.select('event_plans', 'select=id,user_id');
    assert.equal(res.data.filter((e) => e.user_id === customer.id).length, 0);
  });
});

describe('rider payouts', () => {
  test('a payout claims exactly the unpaid earnings', async () => {
    // Two completed jobs, so there is a real balance to withdraw.
    for (let i = 0; i < 2; i++) {
      const pickup = await bookPickup('cash_on_pickup');
      await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
      for (const status of ['en_route', 'arrived', 'collecting']) {
        await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status });
      }
      await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });
    }

    const unpaid = await serviceClient.select(
      'rider_earnings',
      `rider_id=eq.${rider.id}&payout_id=is.null&select=net`,
    );
    const expected = unpaid.data.reduce((sum, e) => sum + Number(e.net), 0);
    assert.ok(expected > 0, 'there should be something to withdraw');

    const res = await rider.rpc('request_payout');
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(Number(res.data.amount), Number(expected.toFixed(2)));
    assert.equal(res.data.status, 'requested');

    const stillUnpaid = await serviceClient.select(
      'rider_earnings',
      `rider_id=eq.${rider.id}&payout_id=is.null&select=id`,
    );
    assert.equal(stillUnpaid.data.length, 0, 'the earnings are now claimed');
  });

  test('a second payout with nothing left is refused', async () => {
    const res = await rider.rpc('request_payout');
    assert.ok(res.status >= 400, 'there is nothing left to withdraw');
  });

  test('a rider cannot approve their own payout', async () => {
    const payout = await serviceClient.select(
      'rider_payouts',
      `rider_id=eq.${rider.id}&select=id&limit=1`,
    );
    const res = await rider.update('rider_payouts', `id=eq.${payout.data[0].id}`, {
      status: 'paid',
    });
    assert.ok(res.status >= 400);
  });

  test('an admin can approve it', async () => {
    const payout = await serviceClient.select(
      'rider_payouts',
      `rider_id=eq.${rider.id}&select=id&limit=1`,
    );
    const res = await admin.update('rider_payouts', `id=eq.${payout.data[0].id}`, {
      status: 'approved',
      approved_at: new Date().toISOString(),
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
  });

  test('a customer cannot request a payout', async () => {
    const res = await customer.rpc('request_payout');
    assert.ok(res.status >= 400);
  });
});

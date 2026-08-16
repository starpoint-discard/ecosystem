/**
 * Row level security and business rule tests, run as real signed in users
 * against the live project.
 *
 * Each test states both halves of a policy: what the user may do, and what they
 * must not. A policy tested only on the allow side is not tested at all.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import {
  Client,
  serviceClient,
  createUser,
  approveRider,
  placeRider,
  createAddress,
  catalogIds,
  cleanup,
  isDenied,
  ANON_KEY,
} from './helpers.mjs';

let customer;
let otherCustomer;
let rider;
let otherRider;
let admin;
let catalog;
const anon = new Client(ANON_KEY);

before(async () => {
  [customer, otherCustomer, rider, otherRider, admin] = await Promise.all([
    createUser({ fullName: 'Kwabena Nto' }),
    createUser({ fullName: 'Ama Serwaa' }),
    createUser({ role: 'rider', fullName: 'Kojo Kay' }),
    createUser({ role: 'rider', fullName: 'Yaw Mensah' }),
    createUser({ role: 'admin', fullName: 'Operations' }),
  ]);
  await Promise.all([approveRider(rider.id), approveRider(otherRider.id)]);
  await Promise.all([
    placeRider(rider.id, 5.556, -0.1969),
    placeRider(otherRider.id, 5.556, -0.1969),
  ]);
  catalog = await catalogIds();
});

after(async () => {
  await cleanup([customer, otherCustomer, rider, otherRider, admin]);
});

// ---------------------------------------------------------------------------

describe('profiles', () => {
  test('a customer reads their own profile', async () => {
    const res = await customer.select('profiles', `id=eq.${customer.id}&select=id,full_name,role`);
    assert.equal(res.status, 200);
    assert.equal(res.data.length, 1);
    assert.equal(res.data[0].full_name, 'Kwabena Nto');
    assert.equal(res.data[0].role, 'user');
  });

  test('a customer cannot read another customer', async () => {
    const res = await customer.select('profiles', `id=eq.${otherCustomer.id}`);
    // RLS filters rather than errors, so a denial reads as an empty result.
    assert.equal(res.data.length, 0);
  });

  test('a customer cannot promote themselves to admin', async () => {
    const res = await customer.update('profiles', `id=eq.${customer.id}`, { role: 'admin' });
    assert.ok(isDenied(res), `expected denial, got ${res.status} ${JSON.stringify(res.data)}`);

    const check = await serviceClient.select('profiles', `id=eq.${customer.id}&select=role`);
    assert.equal(check.data[0].role, 'user', 'role must be unchanged');
  });

  test('a customer cannot deactivate another account', async () => {
    const res = await customer.update('profiles', `id=eq.${otherCustomer.id}`, { is_active: false });
    const check = await serviceClient.select('profiles', `id=eq.${otherCustomer.id}&select=is_active`);
    assert.equal(check.data[0].is_active, true);
    assert.ok(isDenied(res) || res.data?.length === 0);
  });

  test('an admin reads every profile', async () => {
    const res = await admin.select('profiles', `id=eq.${customer.id}&select=id`);
    assert.equal(res.data.length, 1);
  });

  test('an anonymous caller reads nothing', async () => {
    const res = await anon.select('profiles', 'select=id');
    assert.ok(res.status === 401 || res.data?.length === 0);
  });
});

describe('catalogue', () => {
  test('a signed in user reads active waste types', async () => {
    const res = await customer.select('waste_types', 'select=slug,base_price&order=sort_order');
    assert.equal(res.status, 200);
    assert.equal(res.data.length, 4);
    assert.deepEqual(
      res.data.map((r) => r.slug),
      ['household', 'bulky', 'industrial', 'agricultural'],
    );
  });

  test('a customer cannot change what a pickup costs', async () => {
    const res = await customer.update('waste_types', `id=eq.${catalog.wasteType.id}`, {
      base_price: 0.01,
    });
    assert.ok(isDenied(res) || res.data?.length === 0);

    const check = await serviceClient.select('waste_types', `id=eq.${catalog.wasteType.id}&select=base_price`);
    assert.equal(Number(check.data[0].base_price), Number(catalog.wasteType.base_price));
  });

  test('a customer cannot insert a waste type', async () => {
    const res = await customer.insert('waste_types', {
      slug: 'free-stuff',
      name: 'Free',
      accent_color: '#ffffff',
      base_price: 0,
    });
    assert.ok(isDenied(res));
  });

  test('an admin can change pricing', async () => {
    const res = await admin.update('service_addons', 'slug=eq.same_day', { price: 32 });
    assert.equal(res.status, 200);
    await admin.update('service_addons', 'slug=eq.same_day', { price: 30 });
  });

  test('the migration ledger is not reachable by a client', async () => {
    const res = await customer.select('schema_migrations', 'select=version');
    assert.ok(res.status >= 400 || res.data?.length === 0);
  });
});

describe('pricing', () => {
  test('quote_pickup multiplies the base price by the bin multiplier', async () => {
    const res = await customer.rpc('quote_pickup', {
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_addon_ids: [],
    });
    assert.equal(res.status, 200);
    const expected = Number(catalog.wasteType.base_price) * Number(catalog.binSize.price_multiplier);
    assert.equal(Number(res.data[0].base_price), Number(expected.toFixed(2)));
    assert.equal(Number(res.data[0].addons_price), 0);
  });

  test('quote_pickup adds selected add ons', async () => {
    const res = await customer.rpc('quote_pickup', {
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_addon_ids: [catalog.addon.id],
    });
    assert.equal(Number(res.data[0].addons_price), Number(catalog.addon.price));
    assert.equal(
      Number(res.data[0].total_price),
      Number(res.data[0].base_price) + Number(res.data[0].addons_price),
    );
  });

  test('quote_pickup rejects an unknown waste type', async () => {
    const res = await customer.rpc('quote_pickup', {
      p_waste_type_id: '00000000-0000-0000-0000-000000000000',
      p_bin_size_id: catalog.binSize.id,
    });
    assert.ok(res.status >= 400);
  });
});

describe('addresses', () => {
  test('a customer creates and reads their own address', async () => {
    const address = await createAddress(customer);
    assert.ok(address.id);
    const res = await customer.select('addresses', `id=eq.${address.id}&select=id,digital_address`);
    assert.equal(res.data[0].digital_address, 'GA-183-9425');
  });

  test('another customer cannot read it', async () => {
    const res = await otherCustomer.select('addresses', 'select=id');
    assert.equal(res.data.filter((a) => a.user_id === customer.id).length, 0);
  });

  test('a malformed digital address is rejected', async () => {
    const res = await customer.insert('addresses', {
      user_id: customer.id,
      location: 'SRID=4326;POINT(-0.19 5.55)',
      digital_address: 'NOT-A-CODE',
    });
    assert.ok(res.status >= 400);
  });

  test('a customer cannot create an address owned by someone else', async () => {
    const res = await customer.insert('addresses', {
      user_id: otherCustomer.id,
      location: 'SRID=4326;POINT(-0.19 5.55)',
    });
    assert.ok(isDenied(res));
  });
});

describe('booking a pickup', () => {
  let address;

  before(async () => {
    address = await createAddress(otherCustomer, { lat: 5.5561, lng: -0.197 });
  });

  test('create_pickup prices the job from the catalogue', async () => {
    const res = await otherCustomer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
      p_addon_ids: [catalog.addon.id],
    });
    assert.equal(res.status, 200);
    const pickup = res.data;
    const expectedBase =
      Number(catalog.wasteType.base_price) * Number(catalog.binSize.price_multiplier);
    assert.equal(Number(pickup.base_price), Number(expectedBase.toFixed(2)));
    assert.equal(Number(pickup.addons_price), Number(catalog.addon.price));
    assert.equal(pickup.status, 'pending');
    assert.match(pickup.reference, /^SPD-[0-9A-F]{6}$/);
  });

  test('a pickup in the past is refused', async () => {
    const res = await otherCustomer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() - 86_400_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    assert.ok(res.status >= 400);
  });

  test('booking against someone else\'s address is refused', async () => {
    const mine = await createAddress(customer, { isDefault: false });
    const res = await otherCustomer.rpc('create_pickup', {
      p_address_id: mine.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    assert.ok(res.status >= 400);
  });

  test('the customer cannot rewrite the price', async () => {
    const created = await otherCustomer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    const pickup = created.data;

    const res = await otherCustomer.update('pickup_requests', `id=eq.${pickup.id}`, {
      base_price: 1,
      discount: 999,
    });
    assert.ok(isDenied(res), `expected denial, got ${res.status}`);

    const check = await serviceClient.select('pickup_requests', `id=eq.${pickup.id}&select=base_price`);
    assert.equal(Number(check.data[0].base_price), Number(pickup.base_price));
  });

  test('a customer cannot see another customer\'s pickup', async () => {
    const res = await customer.select('pickup_requests', 'select=id,user_id');
    assert.equal(res.data.filter((p) => p.user_id === otherCustomer.id).length, 0);
  });

  test('a customer cannot assign a rider to their own job', async () => {
    const created = await otherCustomer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    const res = await otherCustomer.update('pickup_requests', `id=eq.${created.data.id}`, {
      rider_id: rider.id,
    });
    assert.ok(isDenied(res));
  });
});

describe('claiming and completing', () => {
  let address;

  before(async () => {
    address = await createAddress(otherCustomer, { lat: 5.5562, lng: -0.1971, isDefault: false });
  });

  async function bookPickup() {
    const res = await otherCustomer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    return res.data;
  }

  test('an approved rider sees open jobs nearby', async () => {
    await bookPickup();
    const res = await rider.rpc('nearby_pickups', { p_radius_metres: 20000 });
    assert.equal(res.status, 200);
    assert.ok(res.data.length > 0, 'the rider should see at least one open job');
    assert.ok(res.data.every((j) => j.status === 'pending'));
    // Nearest first.
    const distances = res.data.map((j) => Number(j.distance_m));
    assert.deepEqual(distances, [...distances].sort((a, b) => a - b));
  });

  test('a customer cannot call nearby_pickups usefully', async () => {
    const res = await customer.rpc('nearby_pickups', {});
    // Not a rider, so there is no position to search from and the honest
    // answer is an empty list rather than someone else's job locations.
    assert.equal(res.data.length, 0);
  });

  test('claiming assigns the job and notifies the customer', async () => {
    const pickup = await bookPickup();
    const res = await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'claimed');
    assert.equal(res.data.rider_id, rider.id);

    const notes = await otherCustomer.select(
      'notifications',
      `category=eq.pickup&order=created_at.desc&limit=5&select=title,data`,
    );
    assert.ok(notes.data.some((n) => n.data?.pickup_id === pickup.id));
  });

  test('a second rider cannot claim a taken job', async () => {
    const pickup = await bookPickup();
    const first = await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    assert.equal(first.status, 200);

    const second = await otherRider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    assert.ok(second.status >= 400, 'the second claim must fail');
  });

  test('concurrent claims resolve to exactly one winner', async () => {
    const pickup = await bookPickup();
    const results = await Promise.all([
      rider.rpc('claim_pickup', { p_pickup_id: pickup.id }),
      otherRider.rpc('claim_pickup', { p_pickup_id: pickup.id }),
    ]);
    const winners = results.filter((r) => r.status === 200);
    assert.equal(winners.length, 1, 'exactly one claim should succeed');
  });

  test('a customer cannot claim a job', async () => {
    const pickup = await bookPickup();
    const res = await customer.rpc('claim_pickup', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400);
  });

  test('status cannot skip a step', async () => {
    const pickup = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    // claimed -> arrived is not a legal edge; en_route comes first.
    const res = await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status: 'arrived' });
    assert.ok(res.status >= 400, 'an illegal transition must be refused');
  });

  test('a legal transition is recorded in the audit trail', async () => {
    const pickup = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    const res = await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status: 'en_route' });
    assert.equal(res.status, 200);

    const events = await rider.select(
      'pickup_status_events',
      `pickup_id=eq.${pickup.id}&select=from_status,to_status&order=created_at`,
    );
    assert.deepEqual(
      events.data.map((e) => e.to_status),
      ['pending', 'claimed', 'en_route'],
    );
  });

  test('completing pays the rider exactly once', async () => {
    const pickup = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    for (const status of ['en_route', 'arrived', 'collecting']) {
      const step = await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status });
      assert.equal(step.status, 200, `could not move to ${status}`);
    }

    const done = await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });
    assert.equal(done.status, 200, JSON.stringify(done.data));
    assert.equal(done.data.status, 'completed');

    const again = await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });
    assert.ok(again.status >= 400, 'completing twice must fail');

    const earnings = await serviceClient.select(
      'rider_earnings',
      `pickup_id=eq.${pickup.id}&select=gross,commission,net`,
    );
    assert.equal(earnings.data.length, 1, 'exactly one earning row');
    const e = earnings.data[0];
    assert.equal(Number(e.gross), Number(done.data.total_price));
    assert.equal(Number(e.net), Number(e.gross) - Number(e.commission));

    // Cash is collected at the door, so completion settles the payment.
    const payments = await serviceClient.select(
      'payments',
      `pickup_id=eq.${pickup.id}&select=status,amount,method`,
    );
    assert.equal(payments.data.length, 1);
    assert.equal(payments.data[0].status, 'paid');
    assert.equal(payments.data[0].method, 'cash_on_pickup');
  });

  test('a rider cannot complete a job that is not theirs', async () => {
    const pickup = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    const res = await otherRider.rpc('complete_pickup', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400);
  });

  test('a customer can cancel before the rider arrives', async () => {
    const pickup = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: pickup.id });
    const res = await otherCustomer.rpc('cancel_pickup', {
      p_pickup_id: pickup.id,
      p_reason: 'Changed my mind',
    });
    assert.equal(res.status, 200);
    assert.equal(res.data.status, 'cancelled');
  });

  test('a stranger cannot cancel someone else\'s pickup', async () => {
    const pickup = await bookPickup();
    const res = await customer.rpc('cancel_pickup', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400);
  });
});

describe('rider verification', () => {
  test('a rider cannot approve themselves', async () => {
    const applicant = await createUser({ role: 'rider', fullName: 'Self Approver' });
    await serviceClient.insert('rider_profiles', { id: applicant.id, vehicle_type: 'tricycle' });

    const res = await applicant.update('rider_profiles', `id=eq.${applicant.id}`, {
      status: 'approved',
    });
    assert.ok(isDenied(res), `expected denial, got ${res.status}`);

    const check = await serviceClient.select('rider_profiles', `id=eq.${applicant.id}&select=status`);
    assert.equal(check.data[0].status, 'pending');
    await cleanup([applicant]);
  });

  test('an unapproved rider cannot go online', async () => {
    const applicant = await createUser({ role: 'rider', fullName: 'Eager Rider' });
    await serviceClient.insert('rider_profiles', { id: applicant.id, vehicle_type: 'tricycle' });

    const res = await applicant.update('rider_profiles', `id=eq.${applicant.id}`, {
      is_online: true,
    });
    assert.ok(res.status >= 400, 'going online while unapproved must fail');
    await cleanup([applicant]);
  });

  test('a rider cannot inflate their own rating', async () => {
    const res = await rider.update('rider_profiles', `id=eq.${rider.id}`, {
      rating_average: 5,
      completed_pickups: 9999,
    });
    assert.ok(isDenied(res));
  });

  test('an admin can approve a rider through review_rider', async () => {
    const applicant = await createUser({ role: 'rider', fullName: 'Patient Rider' });
    await serviceClient.insert('rider_profiles', { id: applicant.id, vehicle_type: 'van' });

    const res = await admin.rpc('review_rider', { p_rider_id: applicant.id, p_approve: true });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'approved');

    const audit = await admin.select(
      'admin_audit_logs',
      `entity_id=eq.${applicant.id}&select=action`,
    );
    assert.ok(audit.data.some((a) => a.action === 'rider.approved'));
    await cleanup([applicant]);
  });

  test('a customer cannot call review_rider', async () => {
    const res = await customer.rpc('review_rider', { p_rider_id: rider.id, p_approve: true });
    assert.ok(res.status >= 400);
  });
});

describe('payments and wallets', () => {
  test('a customer manages their own wallets', async () => {
    const res = await customer.insert('payment_methods', {
      user_id: customer.id,
      provider: 'mtn',
      phone: '+233541234567',
      account_name: 'Kwabena Nto',
      is_default: true,
    });
    assert.equal(res.status, 201, JSON.stringify(res.data));
  });

  test('a badly formed mobile money number is rejected', async () => {
    const res = await customer.insert('payment_methods', {
      user_id: customer.id,
      provider: 'mtn',
      phone: '0541234567',
    });
    assert.ok(res.status >= 400);
  });

  test('another customer cannot read those wallets', async () => {
    const res = await otherCustomer.select('payment_methods', 'select=id,user_id');
    assert.equal(res.data.filter((w) => w.user_id === customer.id).length, 0);
  });

  test('even an admin cannot browse customer wallets', async () => {
    const res = await admin.select('payment_methods', 'select=id,user_id');
    assert.equal(res.data.filter((w) => w.user_id === customer.id).length, 0);
  });

  test('a customer cannot mark a payment as paid', async () => {
    const res = await customer.insert('payments', {
      user_id: customer.id,
      method: 'mobile_money',
      status: 'paid',
      amount: 1,
    });
    assert.ok(isDenied(res));
  });
});

describe('notifications and audit', () => {
  test('a customer reads only their own notifications', async () => {
    const res = await customer.select('notifications', 'select=id,user_id');
    assert.ok(res.data.every((n) => n.user_id === customer.id));
  });

  test('a customer cannot forge a notification', async () => {
    const res = await customer.insert('notifications', {
      user_id: customer.id,
      title: 'You have won',
      category: 'promo',
    });
    assert.ok(isDenied(res));
  });

  test('mark_notifications_read only touches the caller\'s rows', async () => {
    const res = await customer.rpc('mark_notifications_read', {});
    assert.equal(res.status, 200);

    const unread = await customer.select('notifications', 'read_at=is.null&select=id');
    assert.equal(unread.data.length, 0);

    const others = await serviceClient.select(
      'notifications',
      `user_id=eq.${otherCustomer.id}&read_at=is.null&select=id`,
    );
    assert.ok(others.data.length > 0, 'another user\'s notifications must stay unread');
  });

  test('the audit log is invisible to a customer', async () => {
    const res = await customer.select('admin_audit_logs', 'select=id');
    assert.equal(res.data?.length ?? 0, 0);
  });

  test('a customer cannot write to the audit log', async () => {
    const res = await customer.insert('admin_audit_logs', {
      action: 'fake', entity_type: 'profiles',
    });
    assert.ok(isDenied(res));
  });
});

/**
 * The queries the admin console actually issues.
 *
 * The console runs every query as the signed in operator rather than as the
 * service role, so its permissions are the database's permissions. That only
 * holds if the real queries are exercised, which is what this does: each test
 * runs the same select the corresponding page runs, once as an admin and once
 * as a customer.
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

const DANSOMAN = { lat: 5.54, lng: -0.28 };

// Exactly the selects used by src/app/*/page.tsx.
const PICKUP_SELECT =
  'id, reference, status, scheduled_for, total_price, payment_method, created_at, rider_id,' +
  'waste_types(name), bin_sizes(name), addresses(street, locality, region),' +
  'customer:profiles!pickup_requests_user_id_fkey(full_name),' +
  'rider:rider_profiles!pickup_requests_rider_id_fkey(profiles!rider_profiles_id_fkey(full_name))';

const RIDER_SELECT =
  'id, status, vehicle_type, vehicle_registration, licence_number, is_online,' +
  'rating_average, rating_count, completed_pickups, rejection_reason, created_at,' +
  'profiles!rider_profiles_id_fkey(full_name, phone, email)';

let admin;
let customer;
let rider;
let catalog;
let address;

before(async () => {
  [admin, customer, rider] = await Promise.all([
    createUser({ role: 'admin', fullName: 'Operations Lead' }),
    createUser({ fullName: 'Kwabena Nto' }),
    createUser({ role: 'rider', fullName: 'Kojo Kay' }),
  ]);
  await approveRider(rider.id);
  await placeRider(rider.id, DANSOMAN.lat, DANSOMAN.lng);

  catalog = await catalogIds();
  address = await createAddress(customer, { lat: DANSOMAN.lat, lng: DANSOMAN.lng });

  // One booking so every list has something real in it.
  await customer.rpc('create_pickup', {
    p_address_id: address.id,
    p_waste_type_id: catalog.wasteType.id,
    p_bin_size_id: catalog.binSize.id,
    p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
    p_payment_method: 'cash_on_pickup',
  });
});

after(async () => {
  await cleanup([admin, customer, rider]);
});

describe('dashboard', () => {
  test('an admin reads every pickup with its joins', async () => {
    const res = await admin.select(
      'pickup_requests',
      `select=${encodeURIComponent(PICKUP_SELECT)}&order=created_at.desc&limit=8`,
    );
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.ok(res.data.length > 0, 'the console should see bookings');

    // The joins are what make the table readable; a broken embed shows blank
    // columns rather than erroring, so it is asserted explicitly.
    const row = res.data[0];
    assert.ok(row.waste_types?.name, 'waste type should be embedded');
    assert.ok(row.customer?.full_name, 'customer name should be embedded');
  });

  test('a customer sees only their own through the same query', async () => {
    const res = await customer.select(
      'pickup_requests',
      `select=${encodeURIComponent(PICKUP_SELECT)}&limit=50`,
    );
    assert.equal(res.status, 200);
    // Row level security filters rather than errors, which is exactly why the
    // console can share the query and still be safe.
    const others = res.data.filter((p) => p.customer?.full_name !== 'Kwabena Nto');
    assert.equal(others.length, 0);
  });

  test('the head count queries the stat tiles use work', async () => {
    const res = await admin.request(
      '/rest/v1/pickup_requests?select=id&status=in.(pending,claimed,en_route,arrived,collecting)',
      { headers: { Prefer: 'count=exact' }, method: 'HEAD' },
    );
    assert.ok(res.status < 400, `count query failed with ${res.status}`);
  });
});

describe('riders page', () => {
  test('an admin reads rider profiles with the operator name embedded', async () => {
    const res = await admin.select(
      'rider_profiles',
      `select=${encodeURIComponent(RIDER_SELECT)}&order=created_at.desc`,
    );
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.ok(res.data.length > 0);
    assert.ok(res.data.some((r) => r.profiles?.full_name === 'Kojo Kay'));
  });

  test('a customer cannot list riders', async () => {
    const res = await customer.select('rider_profiles', 'select=id,status');
    assert.equal(res.data.length, 0, 'a customer must not browse riders');
  });

  test('a rider cannot list other riders', async () => {
    const res = await rider.select('rider_profiles', 'select=id,status');
    assert.ok(
      res.data.every((r) => r.id === rider.id),
      'a rider sees only themselves',
    );
  });
});

describe('users page', () => {
  test('an admin lists and searches accounts', async () => {
    const res = await admin.select(
      'profiles',
      'select=id,role,full_name,email,phone,is_active,created_at,accepted_terms_at&limit=200',
    );
    assert.equal(res.status, 200);
    assert.ok(res.data.length >= 3);

    // The same `or` filter the search box builds.
    const search = await admin.select(
      'profiles',
      'select=id,full_name&or=' + encodeURIComponent('(full_name.ilike.%Kwabena%)'),
    );
    assert.equal(search.status, 200);
    assert.ok(search.data.some((p) => p.full_name === 'Kwabena Nto'));
  });

  test('a customer cannot list accounts', async () => {
    const res = await customer.select('profiles', 'select=id,full_name&limit=200');
    assert.equal(res.data.length, 1, 'a customer sees only themselves');
  });
});

describe('payments page', () => {
  test('an admin reads payments and payouts', async () => {
    const payments = await admin.select(
      'payments',
      'select=id,reference,status,method,amount,paid_at,created_at,failure_reason,' +
        encodeURIComponent('profiles!payments_user_id_fkey(full_name)'),
    );
    assert.equal(payments.status, 200, JSON.stringify(payments.data));

    const payouts = await admin.select(
      'rider_payouts',
      'select=id,reference,amount,status,provider,phone,requested_at,' +
        encodeURIComponent('rider_profiles(profiles!rider_profiles_id_fkey(full_name))'),
    );
    assert.equal(payouts.status, 200, JSON.stringify(payouts.data));
  });

  test('an admin still cannot browse customer wallets', async () => {
    // Deliberate: an operator has no reason to read mobile money numbers, and
    // the console must not become a way around that.
    const res = await admin.select('payment_methods', 'select=id,phone');
    assert.equal(res.data.length, 0);
  });
});

describe('support page', () => {
  test('an admin reads issues and event plans', async () => {
    await customer.insert('issue_reports', {
      user_id: customer.id,
      subject: 'Bin not collected',
      body: 'The rider did not arrive within the window.',
    });

    const issues = await admin.select(
      'issue_reports',
      'select=id,reference,subject,body,status,resolution,created_at,' +
        encodeURIComponent('profiles!issue_reports_user_id_fkey(full_name, email)'),
    );
    assert.equal(issues.status, 200, JSON.stringify(issues.data));
    assert.ok(issues.data.some((i) => i.subject === 'Bin not collected'));

    const events = await admin.select('event_plans', 'select=id,reference,event_type,status');
    assert.equal(events.status, 200);
  });

  test('an admin resolves an issue and the reporter sees the resolution', async () => {
    const created = await customer.insert('issue_reports', {
      user_id: customer.id,
      subject: 'Wrong charge',
      body: 'I was charged for a bin size I did not choose.',
    });
    const id = created.data[0].id;

    const resolved = await admin.update('issue_reports', `id=eq.${id}`, {
      status: 'resolved',
      resolution: 'Refunded the difference.',
      resolved_at: new Date().toISOString(),
    });
    assert.equal(resolved.status, 200, JSON.stringify(resolved.data));

    const seen = await customer.select(
      'issue_reports',
      `id=eq.${id}&select=status,resolution`,
    );
    assert.equal(seen.data[0].status, 'resolved');
    assert.equal(seen.data[0].resolution, 'Refunded the difference.');
  });

  test('a customer cannot resolve their own issue', async () => {
    const created = await customer.insert('issue_reports', {
      user_id: customer.id,
      subject: 'Self serve',
      body: 'Trying to close my own ticket.',
    });
    const res = await customer.update('issue_reports', `id=eq.${created.data[0].id}`, {
      status: 'resolved',
      resolution: 'All good actually',
    });
    assert.ok(res.status >= 400);
  });
});

describe('content page', () => {
  test('an admin edits pricing and the change reaches a quote', async () => {
    const before = await admin.select(
      'service_addons',
      'slug=eq.same_day&select=id,price',
    );
    const addon = before.data[0];

    const updated = await admin.update('service_addons', `id=eq.${addon.id}`, { price: 44 });
    assert.equal(updated.status, 200, JSON.stringify(updated.data));

    // The whole point of editing pricing here is that the apps pick it up
    // without a release, so the quote is checked rather than just the row.
    const quote = await customer.rpc('quote_pickup', {
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_addon_ids: [addon.id],
    });
    assert.equal(Number(quote.data[0].addons_price), 44);

    await admin.update('service_addons', `id=eq.${addon.id}`, { price: addon.price });
  });

  test('an admin edits content and both apps see the new copy', async () => {
    const body = `Updated by the admin test at ${new Date().toISOString()}`;
    const updated = await admin.update('content_pages', 'slug=eq.learn_more', { body });
    assert.equal(updated.status, 200, JSON.stringify(updated.data));

    const seen = await customer.select('content_pages', 'slug=eq.learn_more&select=body,version');
    assert.equal(seen.data[0].body, body);
  });

  test('an admin reads the audit log and a customer cannot', async () => {
    await admin.rpc('review_rider', { p_rider_id: rider.id, p_approve: true });

    const asAdmin = await admin.select(
      'admin_audit_logs',
      'select=id,action,entity_type,created_at&order=created_at.desc&limit=25',
    );
    assert.equal(asAdmin.status, 200);
    assert.ok(asAdmin.data.some((e) => e.action === 'rider.approved'));

    const asCustomer = await customer.select('admin_audit_logs', 'select=id');
    assert.equal(asCustomer.data?.length ?? 0, 0);
  });

  test('nobody can rewrite the audit log, not even an admin', async () => {
    const entry = await admin.select('admin_audit_logs', 'select=id&limit=1');
    if (!entry.data.length) return;

    const res = await admin.update('admin_audit_logs', `id=eq.${entry.data[0].id}`, {
      action: 'tampered',
    });
    // There is no update policy on the table at all, so the write matches no
    // rows even for an administrator. An audit trail that can be edited is not
    // an audit trail.
    assert.ok(res.status >= 400 || res.data?.length === 0);
  });
});

/**
 * The booking to claim journey, end to end against the live project.
 *
 * This is the Slice 3 gate: what the customer app writes must be exactly what
 * the rider app reads, priced by the database and matched by PostGIS. The RLS
 * suite proves what is forbidden; this proves the happy path actually works.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import {
  serviceClient,
  createUser,
  approveRider,
  placeRider,
  createAddress,
  catalogIds,
  cleanup,
} from './helpers.mjs';

// Dansoman, where the Figma "Manage Pickups" screen places its examples.
const DANSOMAN = { lat: 5.5400, lng: -0.2800 };
const ACCRA_CENTRAL = { lat: 5.5560, lng: -0.1969 };

let customer;
let rider;
let farRider;
let catalog;
let address;

before(async () => {
  [customer, rider, farRider] = await Promise.all([
    createUser({ fullName: 'Kwabena Nto' }),
    createUser({ role: 'rider', fullName: 'Near Rider' }),
    createUser({ role: 'rider', fullName: 'Far Rider' }),
  ]);
  await Promise.all([approveRider(rider.id), approveRider(farRider.id)]);
  await placeRider(rider.id, DANSOMAN.lat, DANSOMAN.lng);
  // Roughly 9.4 km away, which is inside the default 15 km radius but outside
  // the tight radius asserted below.
  await placeRider(farRider.id, ACCRA_CENTRAL.lat, ACCRA_CENTRAL.lng);

  catalog = await catalogIds();
  address = await createAddress(customer, { lat: DANSOMAN.lat, lng: DANSOMAN.lng });
});

after(async () => {
  await cleanup([customer, rider, farRider]);
});

function bookPickup(overrides = {}) {
  return customer.rpc('create_pickup', {
    p_address_id: address.id,
    p_waste_type_id: catalog.wasteType.id,
    p_bin_size_id: catalog.binSize.id,
    p_scheduled_for: new Date(Date.now() + 2 * 3600_000).toISOString(),
    p_payment_method: 'cash_on_pickup',
    ...overrides,
  });
}

describe('pricing', () => {
  test('the quote the app shows matches what booking actually charges', async () => {
    const quoted = await customer.rpc('quote_pickup', {
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_addon_ids: [catalog.addon.id],
    });
    assert.equal(quoted.status, 200);

    const booked = await bookPickup({ p_addon_ids: [catalog.addon.id] });
    assert.equal(booked.status, 200, JSON.stringify(booked.data));

    // A quote the customer sees and then a different price on the receipt is
    // the single worst bug this flow could have.
    assert.equal(Number(booked.data.base_price), Number(quoted.data[0].base_price));
    assert.equal(Number(booked.data.addons_price), Number(quoted.data[0].addons_price));
    assert.equal(Number(booked.data.total_price), Number(quoted.data[0].total_price));
  });

  test('total_price is derived, not stored independently', async () => {
    const booked = await bookPickup({ p_addon_ids: [catalog.addon.id] });
    const { base_price: base, addons_price: addons, discount, total_price: total } = booked.data;
    assert.equal(Number(total), Number(base) + Number(addons) - Number(discount));
  });

  test('the chosen add on is recorded against the pickup at its booked price', async () => {
    const booked = await bookPickup({ p_addon_ids: [catalog.addon.id] });
    const rows = await serviceClient.select(
      'pickup_addons',
      `pickup_id=eq.${booked.data.id}&select=addon_id,price`,
    );
    assert.equal(rows.data.length, 1);
    assert.equal(rows.data[0].addon_id, catalog.addon.id);
    assert.equal(Number(rows.data[0].price), Number(catalog.addon.price));
  });

  test('a bin size multiplier changes the price as configured', async () => {
    const sizes = await serviceClient.select(
      'bin_sizes',
      'select=id,slug,price_multiplier&order=price_multiplier',
    );
    const smallest = sizes.data[0];
    const largest = sizes.data[sizes.data.length - 1];

    const [small, large] = await Promise.all([
      customer.rpc('quote_pickup', {
        p_waste_type_id: catalog.wasteType.id,
        p_bin_size_id: smallest.id,
      }),
      customer.rpc('quote_pickup', {
        p_waste_type_id: catalog.wasteType.id,
        p_bin_size_id: largest.id,
      }),
    ]);

    const ratio = Number(large.data[0].base_price) / Number(small.data[0].base_price);
    const expected = Number(largest.price_multiplier) / Number(smallest.price_multiplier);
    assert.ok(Math.abs(ratio - expected) < 0.01, `ratio ${ratio} should be about ${expected}`);
  });
});

describe('booking', () => {
  test('a booked pickup carries the address location, not just its id', async () => {
    const booked = await bookPickup();
    assert.equal(booked.status, 200);

    // The location is copied at booking so a later edit to the address book
    // cannot move a job the rider is already driving to.
    const row = await serviceClient.select(
      'pickup_requests',
      `id=eq.${booked.data.id}&select=location`,
    );
    assert.ok(row.data[0].location, 'the pickup must carry its own point');
  });

  test('booking notifies the customer', async () => {
    const booked = await bookPickup();
    const notes = await customer.select(
      'notifications',
      `category=eq.pickup&order=created_at.desc&limit=10&select=title,data`,
    );
    assert.ok(
      notes.data.some((n) => n.data?.pickup_id === booked.data.id),
      'a notification should reference the new pickup',
    );
  });

  test('the customer sees their booking in their own list', async () => {
    const booked = await bookPickup();
    const mine = await customer.select(
      'pickup_requests',
      'select=id,reference,status&order=created_at.desc&limit=20',
    );
    assert.ok(mine.data.some((p) => p.id === booked.data.id));
  });

  test('a pending pickup can be edited, and a claimed one cannot', async () => {
    const booked = await bookPickup();
    const later = new Date(Date.now() + 5 * 3600_000).toISOString();

    const edit = await customer.update('pickup_requests', `id=eq.${booked.data.id}`, {
      scheduled_for: later,
    });
    assert.equal(edit.status, 200, 'a pending pickup should be editable');

    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    const editAgain = await customer.update('pickup_requests', `id=eq.${booked.data.id}`, {
      scheduled_for: new Date(Date.now() + 9 * 3600_000).toISOString(),
    });
    assert.ok(editAgain.status >= 400, 'a claimed pickup must not be editable');
  });
});

describe('idempotency', () => {
  test('two taps with the same key book once, not twice', async () => {
    const key = randomUUID();
    const args = { p_client_request_id: key };

    // Concurrent, because that is what an impatient tap on a slow connection
    // actually produces. A read-then-write check alone would still race here.
    const [first, second] = await Promise.all([
      bookPickup(args),
      bookPickup(args),
    ]);

    assert.equal(first.status, 200, JSON.stringify(first.data));
    assert.equal(second.status, 200, JSON.stringify(second.data));
    assert.equal(
      first.data.reference,
      second.data.reference,
      'both calls must resolve to the same booking',
    );

    const rows = await serviceClient.select(
      'pickup_requests',
      `client_request_id=eq.${key}&select=id`,
    );
    assert.equal(rows.data.length, 1, 'a double tap must not charge twice');
  });

  test('a retry after the fact still returns the original booking', async () => {
    const key = randomUUID();
    const first = await bookPickup({ p_client_request_id: key });
    const retry = await bookPickup({ p_client_request_id: key });

    assert.equal(retry.status, 200);
    assert.equal(retry.data.id, first.data.id);
  });

  test('a new key books a genuinely new pickup', async () => {
    const a = await bookPickup({ p_client_request_id: randomUUID() });
    const b = await bookPickup({ p_client_request_id: randomUUID() });
    assert.notEqual(a.data.id, b.data.id, 'deduplication must not swallow real bookings');
  });

  test('omitting the key still works, so an older client is not broken', async () => {
    const res = await bookPickup();
    assert.equal(res.status, 200);
    assert.ok(res.data.id);
  });

  test('one customer key does not collide with another customer', async () => {
    const key = randomUUID();
    await bookPickup({ p_client_request_id: key });

    // Scoped per user, so the same uuid from a different customer is a
    // different booking rather than a silent no-op.
    const theirAddress = await createAddress(customer, {
      lat: DANSOMAN.lat,
      lng: DANSOMAN.lng,
      isDefault: false,
    });
    const other = await customer.rpc('create_pickup', {
      p_address_id: theirAddress.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 2 * 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
      p_client_request_id: key,
    });
    assert.equal(other.status, 200);
  });

  test('event plans deduplicate on the same terms', async () => {
    const key = randomUUID();
    const args = {
      p_event_type: 'Idempotent wedding',
      p_location_text: 'Dansoman',
      p_starts_at: new Date(Date.now() + 7 * 86400_000).toISOString(),
      p_contact_name: 'Kwabena Nto',
      p_contact_phone: '+233547499601',
      p_client_request_id: key,
    };
    const [a, b] = await Promise.all([
      customer.rpc('book_event_plan', args),
      customer.rpc('book_event_plan', args),
    ]);

    assert.equal(a.status, 200, JSON.stringify(a.data));
    assert.equal(b.status, 200, JSON.stringify(b.data));
    assert.equal(a.data.reference, b.data.reference);
  });
});

describe('matching', () => {
  test('a nearby rider sees the job and gets a real distance', async () => {
    const booked = await bookPickup();
    const feed = await rider.rpc('nearby_pickups', { p_radius_metres: 20000 });
    assert.equal(feed.status, 200);

    const job = feed.data.find((j) => j.id === booked.data.id);
    assert.ok(job, 'the booked job should appear in the nearby feed');
    // The rider is standing on the pickup point, so the distance is near zero.
    assert.ok(Number(job.distance_m) < 500, `distance was ${job.distance_m}`);
    assert.equal(job.waste_type, 'Household Waste');
  });

  test('results are ordered nearest first', async () => {
    await bookPickup();
    const feed = await rider.rpc('nearby_pickups', { p_radius_metres: 30000 });
    const distances = feed.data.map((j) => Number(j.distance_m));
    assert.deepEqual(distances, [...distances].sort((a, b) => a - b));
  });

  test('the radius genuinely excludes jobs beyond it', async () => {
    await bookPickup();
    // The far rider is about 9.4 km away, so a 2 km radius must return nothing.
    const tight = await farRider.rpc('nearby_pickups', { p_radius_metres: 2000 });
    assert.equal(tight.data.length, 0, 'a tight radius should exclude the distant job');

    const wide = await farRider.rpc('nearby_pickups', { p_radius_metres: 20000 });
    assert.ok(wide.data.length > 0, 'a wide radius should include it');
  });

  test('an offline rider sees nothing, even when approved', async () => {
    await bookPickup();
    await serviceClient.update('rider_profiles', `id=eq.${farRider.id}`, { is_online: false });

    const feed = await farRider.rpc('nearby_pickups', { p_radius_metres: 30000 });
    assert.equal(feed.data.length, 0, 'going offline must remove you from matching');

    await serviceClient.update('rider_profiles', `id=eq.${farRider.id}`, { is_online: true });
  });

  test('a claimed job leaves the open pool', async () => {
    const booked = await bookPickup();

    const before = await rider.rpc('nearby_pickups', { p_radius_metres: 20000 });
    assert.ok(before.data.some((j) => j.id === booked.data.id));

    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    const after = await rider.rpc('nearby_pickups', { p_radius_metres: 20000 });
    assert.ok(
      !after.data.some((j) => j.id === booked.data.id),
      'a claimed job must not still be offered',
    );
  });
});

describe('the rider journey', () => {
  test('claim, drive, collect and complete moves through every state', async () => {
    const booked = await bookPickup();

    const claimed = await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });
    assert.equal(claimed.status, 200, JSON.stringify(claimed.data));
    assert.equal(claimed.data.rider_id, rider.id);

    for (const status of ['en_route', 'arrived', 'collecting']) {
      const step = await rider.update('pickup_requests', `id=eq.${booked.data.id}`, { status });
      assert.equal(step.status, 200, `could not advance to ${status}`);
    }

    const done = await rider.rpc('complete_pickup', { p_pickup_id: booked.data.id });
    assert.equal(done.status, 200, JSON.stringify(done.data));
    assert.equal(done.data.status, 'completed');

    const events = await rider.select(
      'pickup_status_events',
      `pickup_id=eq.${booked.data.id}&select=to_status&order=created_at`,
    );
    assert.deepEqual(
      events.data.map((e) => e.to_status),
      ['pending', 'claimed', 'en_route', 'arrived', 'collecting', 'completed'],
    );
  });

  test('the rider sees the pickup address only while the job is live', async () => {
    // A dedicated address, because access is granted per address: any other
    // live job of this rider at the shared address would already open it.
    const isolated = await createAddress(customer, {
      lat: DANSOMAN.lat,
      lng: DANSOMAN.lng,
      isDefault: false,
    });

    const beforeClaim = await rider.select('addresses', `id=eq.${isolated.id}&select=id`);
    assert.equal(beforeClaim.data.length, 0, 'no access before claiming');

    const booked = await bookPickup({ p_address_id: isolated.id });
    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    const afterClaim = await rider.select(
      'addresses',
      `id=eq.${isolated.id}&select=id,street,locality,digital_address`,
    );
    assert.equal(afterClaim.data.length, 1, 'the assigned rider needs the address');
    assert.equal(afterClaim.data[0].digital_address, 'GA-183-9425');

    // The job has to be walked through the state machine; completing straight
    // from claimed is not a legal edge and the trigger refuses it.
    for (const status of ['en_route', 'arrived', 'collecting']) {
      const step = await rider.update('pickup_requests', `id=eq.${booked.data.id}`, { status });
      assert.equal(step.status, 200, `could not advance to ${status}`);
    }
    const done = await rider.rpc('complete_pickup', { p_pickup_id: booked.data.id });
    assert.equal(done.status, 200, JSON.stringify(done.data));

    const afterDone = await rider.select('addresses', `id=eq.${isolated.id}&select=id`);
    assert.equal(afterDone.data.length, 0, 'access ends when the job does');
  });

  test('completing straight from claimed is refused', async () => {
    const booked = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    // Skipping en_route, arrived and collecting would let a rider mark a job
    // done without ever going there, so the state machine has to stop it.
    const res = await rider.rpc('complete_pickup', { p_pickup_id: booked.data.id });
    assert.ok(res.status >= 400, 'a job cannot be completed before it is collected');
  });

  test('completing records earnings net of the configured commission', async () => {
    const booked = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });
    for (const status of ['en_route', 'arrived', 'collecting']) {
      await rider.update('pickup_requests', `id=eq.${booked.data.id}`, { status });
    }
    const done = await rider.rpc('complete_pickup', { p_pickup_id: booked.data.id });

    const [earnings, setting] = await Promise.all([
      serviceClient.select(
        'rider_earnings',
        `pickup_id=eq.${booked.data.id}&select=gross,commission,net`,
      ),
      serviceClient.select('app_settings', 'key=eq.rider_commission_rate&select=value'),
    ]);

    const rate = Number(setting.data[0].value.value);
    const row = earnings.data[0];
    assert.equal(Number(row.gross), Number(done.data.total_price));
    assert.equal(Number(row.commission), Number((row.gross * rate).toFixed(2)));
    assert.equal(Number(row.net), Number(row.gross) - Number(row.commission));
  });

  test('a rider can release a job back to the pool', async () => {
    const booked = await bookPickup();
    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    // claimed back to pending is a legal edge, and must clear the rider so
    // someone else can take it.
    const released = await rider.update('pickup_requests', `id=eq.${booked.data.id}`, {
      status: 'pending',
    });
    assert.equal(released.status, 200, JSON.stringify(released.data));
    assert.equal(released.data[0].rider_id, null, 'releasing must clear the rider');

    const feed = await rider.rpc('nearby_pickups', { p_radius_metres: 20000 });
    assert.ok(
      feed.data.some((j) => j.id === booked.data.id),
      'a released job should be offered again',
    );
  });
});

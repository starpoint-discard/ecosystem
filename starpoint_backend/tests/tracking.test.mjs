/**
 * Live tracking and navigation, against the live project.
 *
 * The Slice 4 gate: the rider's position has to reach the customer's screen
 * with a sane ETA, the route has to be cached and readable by both sides, and
 * contact details must appear only while the job is actually live.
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

// A short encoded polyline at precision 6, as OSRM returns.
const GEOMETRY = 'ohlbBnwvaJ?_pR?_pR';

let customer;
let rider;
let otherRider;
let catalog;
let address;

async function bookAndClaim() {
  const booked = await customer.rpc('create_pickup', {
    p_address_id: address.id,
    p_waste_type_id: catalog.wasteType.id,
    p_bin_size_id: catalog.binSize.id,
    p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
    p_payment_method: 'cash_on_pickup',
  });
  assert.equal(booked.status, 200, JSON.stringify(booked.data));
  const claimed = await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });
  assert.equal(claimed.status, 200, JSON.stringify(claimed.data));
  return booked.data;
}

before(async () => {
  [customer, rider, otherRider] = await Promise.all([
    createUser({ fullName: 'Kwabena Nto', phone: '+233547499601' }),
    createUser({ role: 'rider', fullName: 'Kojo Kay' }),
    createUser({ role: 'rider', fullName: 'Nosy Rider' }),
  ]);
  await Promise.all([approveRider(rider.id), approveRider(otherRider.id)]);
  await Promise.all([
    placeRider(rider.id, DANSOMAN.lat, DANSOMAN.lng),
    placeRider(otherRider.id, DANSOMAN.lat, DANSOMAN.lng),
  ]);
  catalog = await catalogIds();
  address = await createAddress(customer, { lat: DANSOMAN.lat, lng: DANSOMAN.lng });
});

after(async () => {
  await cleanup([customer, rider, otherRider]);
});

describe('saving a route', () => {
  test('caches the geometry, distance and steps', async () => {
    const pickup = await bookAndClaim();

    const saved = await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_steps: [
        { instruction: 'Head east', distance_m: 1200, duration_s: 210 },
        { instruction: 'Arrive at your destination', distance_m: 1200, duration_s: 210 },
      ],
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });
    assert.equal(saved.status, 200, JSON.stringify(saved.data));
    assert.equal(saved.data.geometry, GEOMETRY);
    assert.equal(Number(saved.data.distance_m), 2400);
    assert.equal(saved.data.is_current, true);
  });

  test('seeds trip progress with an immediate ETA', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });

    // The customer should see an ETA straight away, not after the first ping.
    const progress = await serviceClient.select(
      'trip_progress',
      `pickup_id=eq.${pickup.id}&select=distance_remaining_m,duration_remaining_s,eta`,
    );
    assert.equal(progress.data.length, 1);
    assert.equal(Number(progress.data[0].distance_remaining_m), 2400);
    assert.equal(progress.data[0].duration_remaining_s, 420);
    assert.ok(progress.data[0].eta, 'an ETA should be set immediately');
  });

  test('a reroute supersedes the previous route rather than duplicating it', async () => {
    const pickup = await bookAndClaim();
    for (const distance of [2400, 3100]) {
      const res = await rider.rpc('save_pickup_route', {
        p_pickup_id: pickup.id,
        p_geometry: GEOMETRY,
        p_distance_m: distance,
        p_duration_s: 400,
        p_origin_lat: DANSOMAN.lat,
        p_origin_lng: DANSOMAN.lng,
      });
      assert.equal(res.status, 200, JSON.stringify(res.data));
    }

    const current = await serviceClient.select(
      'pickup_routes',
      `pickup_id=eq.${pickup.id}&is_current=is.true&select=distance_m`,
    );
    // The unique index allows exactly one live route per leg.
    assert.equal(current.data.length, 1);
    assert.equal(Number(current.data[0].distance_m), 3100);

    const all = await serviceClient.select(
      'pickup_routes',
      `pickup_id=eq.${pickup.id}&select=id`,
    );
    assert.equal(all.data.length, 2, 'the superseded route is kept for audit');
  });

  test('a rider cannot save a route onto a job that is not theirs', async () => {
    const pickup = await bookAndClaim();
    const res = await otherRider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 1000,
      p_duration_s: 200,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });
    assert.ok(res.status >= 400);
  });
});

describe('position heartbeat', () => {
  test('records the position and advances progress in one call', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });

    const res = await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat + 0.005,
      p_lng: DANSOMAN.lng,
      p_heading: 90,
      p_speed_mps: 8,
      p_pickup_id: pickup.id,
      p_distance_remaining_m: 1200,
      p_step_index: 1,
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(Number(res.data.distance_remaining_m), 1200);
    assert.equal(res.data.current_step_index, 1);
    assert.ok(res.data.eta, 'an ETA should be recomputed');

    // 1200 m at 8 m/s is about 150 s.
    assert.ok(
      res.data.duration_remaining_s > 60 && res.data.duration_remaining_s < 400,
      `duration was ${res.data.duration_remaining_s}`,
    );
  });

  test('the ETA smooths rather than tracking each sample exactly', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });

    for (const speed of [8, 8, 8]) {
      await rider.rpc('push_rider_position', {
        p_lat: DANSOMAN.lat,
        p_lng: DANSOMAN.lng,
        p_speed_mps: speed,
        p_pickup_id: pickup.id,
        p_distance_remaining_m: 1200,
      });
    }
    const steady = await serviceClient.select(
      'trip_progress',
      `pickup_id=eq.${pickup.id}&select=duration_remaining_s,observed_speed_mps`,
    );

    // A single crawl at a junction must not send the countdown flying.
    await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat,
      p_lng: DANSOMAN.lng,
      p_speed_mps: 1,
      p_pickup_id: pickup.id,
      p_distance_remaining_m: 1200,
    });
    const afterStop = await serviceClient.select(
      'trip_progress',
      `pickup_id=eq.${pickup.id}&select=duration_remaining_s,observed_speed_mps`,
    );

    const before = steady.data[0].duration_remaining_s;
    const after = afterStop.data[0].duration_remaining_s;
    assert.ok(
      after < before * 2,
      `one slow sample changed the ETA from ${before}s to ${after}s`,
    );
    assert.ok(Number(afterStop.data[0].observed_speed_mps) > 1, 'speed should be smoothed');
  });

  test('every ping is kept in the location history', async () => {
    const pickup = await bookAndClaim();
    const before = await serviceClient.select(
      'rider_locations',
      `rider_id=eq.${rider.id}&select=id`,
    );

    await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat,
      p_lng: DANSOMAN.lng,
      p_pickup_id: pickup.id,
    });

    const after = await serviceClient.select(
      'rider_locations',
      `rider_id=eq.${rider.id}&select=id`,
    );
    assert.equal(after.data.length, before.data.length + 1);
  });

  test('a position with no job still records, and returns nothing', async () => {
    const res = await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat,
      p_lng: DANSOMAN.lng,
    });
    assert.equal(res.status, 200);
  });

  test('a rider cannot push against a job that is not theirs', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });

    const res = await otherRider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat,
      p_lng: DANSOMAN.lng,
      p_pickup_id: pickup.id,
      p_distance_remaining_m: 10,
    });
    assert.ok(res.status >= 400);
  });
});

describe('the customer tracking view', () => {
  test('returns the rider position, route and ETA', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });
    await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat + 0.002,
      p_lng: DANSOMAN.lng,
      p_heading: 45,
      p_speed_mps: 7,
      p_pickup_id: pickup.id,
      p_distance_remaining_m: 900,
      p_step_index: 0,
    });

    const res = await customer.rpc('pickup_tracking', { p_pickup_id: pickup.id });
    assert.equal(res.status, 200, JSON.stringify(res.data));

    const view = res.data[0];
    assert.equal(view.rider_name, 'Kojo Kay');
    assert.ok(view.rider_lat && view.rider_lng, 'the rider position should be present');
    assert.equal(view.route_geometry, GEOMETRY);
    assert.ok(view.eta);
    assert.equal(Number(view.distance_remaining_m), 900);
  });

  test('the rider phone is shown while live and withheld afterwards', async () => {
    const pickup = await bookAndClaim();

    const live = await customer.rpc('pickup_tracking', { p_pickup_id: pickup.id });
    assert.ok(live.data[0].rider_phone !== undefined);

    for (const status of ['en_route', 'arrived', 'collecting']) {
      await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status });
    }
    await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });

    const done = await customer.rpc('pickup_tracking', { p_pickup_id: pickup.id });
    assert.equal(done.data[0].rider_phone, null, 'the number must not outlive the job');
  });

  test('a stranger cannot track someone else\'s pickup', async () => {
    const pickup = await bookAndClaim();
    const res = await otherRider.rpc('pickup_tracking', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400);
  });
});

describe('the rider job view', () => {
  test('gives the rider the customer name, phone and address', async () => {
    const pickup = await bookAndClaim();

    const res = await rider.rpc('job_details', { p_pickup_id: pickup.id });
    assert.equal(res.status, 200, JSON.stringify(res.data));

    const job = res.data[0];
    assert.equal(job.customer_name, 'Kwabena Nto');
    assert.equal(job.customer_phone, '+233547499601');
    assert.equal(job.locality, 'Dansoman');
    assert.equal(job.digital_address, 'GA-183-9425');
    assert.ok(job.pickup_lat && job.pickup_lng);
  });

  test('the customer phone is withheld once the job is finished', async () => {
    const pickup = await bookAndClaim();
    for (const status of ['en_route', 'arrived', 'collecting']) {
      await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status });
    }
    await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });

    const res = await rider.rpc('job_details', { p_pickup_id: pickup.id });
    assert.equal(res.status, 200);
    assert.equal(res.data[0].customer_phone, null, 'contact ends with the job');
    // The record itself remains, so history still works.
    assert.equal(res.data[0].customer_name, 'Kwabena Nto');
  });

  test('another rider cannot read the job', async () => {
    const pickup = await bookAndClaim();
    const res = await otherRider.rpc('job_details', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400);
  });

  test('the customer cannot use the rider view to read their own job', async () => {
    const pickup = await bookAndClaim();
    const res = await customer.rpc('job_details', { p_pickup_id: pickup.id });
    assert.ok(res.status >= 400, 'job_details is for the assigned rider only');
  });
});

describe('rider performance', () => {
  test('reports completions, earnings and distance', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: GEOMETRY,
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });
    for (const status of ['en_route', 'arrived', 'collecting']) {
      await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status });
    }
    await rider.rpc('complete_pickup', { p_pickup_id: pickup.id });

    const res = await rider.rpc('rider_performance', { p_days: 30 });
    assert.equal(res.status, 200, JSON.stringify(res.data));

    const stats = res.data[0];
    assert.ok(Number(stats.completed_pickups) >= 1);
    assert.ok(Number(stats.gross_earnings) > 0);
    assert.ok(Number(stats.net_earnings) > 0);
    assert.ok(
      Number(stats.net_earnings) < Number(stats.gross_earnings),
      'commission should have been taken',
    );
  });

  test('a customer gets nothing from the rider performance view', async () => {
    const res = await customer.rpc('rider_performance', { p_days: 30 });
    assert.equal(res.data.length, 0);
  });
});

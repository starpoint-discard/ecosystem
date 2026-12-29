/**
 * Offering a job to the riders near it.
 *
 * Nothing told a rider a job existed. A pickup was created, it sat in the
 * pool, and the only way to learn about it was to open the Jobs tab and pull
 * to refresh. Every courier app a rider here has used works the other way
 * round, and without it the service only functions while somebody happens to
 * be staring at the screen.
 *
 * The matching rules deliberately mirror `nearby_pickups`, so a rider is only
 * offered jobs the feed would also show them. An offer for a job that then
 * does not appear is worse than no offer at all, so the first test below
 * compares the two directly rather than restating the rules.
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
/** Tema, about 30km east of Dansoman, so comfortably outside the radius. */
const TEMA = { lat: 5.6698, lng: -0.0166 };

let customer;
let nearRider;
let farRider;
let offlineRider;
let pendingRider;
let catalog;
let address;

const offersFor = async (riderId) => {
  const res = await serviceClient.select(
    'notifications',
    `user_id=eq.${riderId}&category=eq.job_offer&select=id,title,body,data`,
  );
  return res.data ?? [];
};

async function bookPickup() {
  const res = await customer.rpc('create_pickup', {
    p_address_id: address.id,
    p_waste_type_id: catalog.wasteType.id,
    p_bin_size_id: catalog.binSize.id,
    p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
    p_payment_method: 'cash_on_pickup',
  });
  assert.equal(res.status, 200, JSON.stringify(res.data));
  return res.data;
}

before(async () => {
  [customer, nearRider, farRider, offlineRider, pendingRider] =
    await Promise.all([
      createUser({ fullName: 'Offer Customer' }),
      createUser({ role: 'rider', fullName: 'Near Rider' }),
      createUser({ role: 'rider', fullName: 'Far Rider' }),
      createUser({ role: 'rider', fullName: 'Offline Rider' }),
      createUser({ role: 'rider', fullName: 'Pending Rider' }),
    ]);

  await Promise.all([
    approveRider(nearRider.id),
    approveRider(farRider.id),
    approveRider(offlineRider.id),
  ]);

  await Promise.all([
    placeRider(nearRider.id, DANSOMAN.lat, DANSOMAN.lng),
    placeRider(farRider.id, TEMA.lat, TEMA.lng),
    placeRider(offlineRider.id, DANSOMAN.lat, DANSOMAN.lng),
  ]);

  // An approved rider who is simply not working right now.
  await serviceClient.update('rider_profiles', `id=eq.${offlineRider.id}`, {
    is_online: false,
  });

  // Applied but never reviewed, and placed anyway, so the test proves the
  // approval check rather than relying on them having no position.
  await pendingRider.rpc('register_as_rider', { p_vehicle_type: 'tricycle' });
  await serviceClient.update('rider_profiles', `id=eq.${pendingRider.id}`, {
    is_online: true,
  });

  catalog = await catalogIds();
  address = await createAddress(customer, {
    lat: DANSOMAN.lat,
    lng: DANSOMAN.lng,
  });
});

after(async () => {
  await cleanup([customer, nearRider, farRider, offlineRider, pendingRider]);
});

describe('who gets offered a new job', () => {
  test('a nearby online approved rider is told, without asking', async () => {
    const pickup = await bookPickup();

    const offers = await offersFor(nearRider.id);
    const mine = offers.filter((o) => o.data.pickup_id === pickup.id);
    assert.equal(mine.length, 1, JSON.stringify(offers));
    assert.equal(mine[0].title, 'New pickup nearby');
  });

  test('the offer carries what the card needs, so it can be shown at once', async () => {
    const pickup = await bookPickup();
    const [offer] = (await offersFor(nearRider.id)).filter(
      (o) => o.data.pickup_id === pickup.id,
    );

    // The rider app renders the offer straight from this. A round trip to
    // fetch the details would mean a blank sheet on a weak connection.
    for (const key of [
      'reference',
      'waste_type',
      'bin_size',
      'locality',
      'total_price',
      'scheduled_for',
      'distance_m',
      // Coordinates, so the offer can be drawn on a map rather than only
      // described as a distance with no direction.
      'lat',
      'lng',
    ]) {
      assert.ok(offer.data[key] !== undefined, `missing ${key}`);
    }
    assert.equal(Number(offer.data.total_price), Number(pickup.total_price));
    assert.ok(Number(offer.data.distance_m) >= 0);
    assert.ok(Math.abs(Number(offer.data.lat) - DANSOMAN.lat) < 0.01);
    assert.ok(Math.abs(Number(offer.data.lng) - DANSOMAN.lng) < 0.01);
  });

  test('a rider too far away is not told', async () => {
    const pickup = await bookPickup();
    const offers = await offersFor(farRider.id);
    assert.equal(
      offers.filter((o) => o.data.pickup_id === pickup.id).length,
      0,
    );
  });

  test('an offline rider is not told', async () => {
    const pickup = await bookPickup();
    const offers = await offersFor(offlineRider.id);
    assert.equal(
      offers.filter((o) => o.data.pickup_id === pickup.id).length,
      0,
    );
  });

  test('a rider still awaiting approval is not told', async () => {
    const pickup = await bookPickup();
    const offers = await offersFor(pendingRider.id);
    assert.equal(
      offers.filter((o) => o.data.pickup_id === pickup.id).length,
      0,
      'an unapproved rider must not be invited to work',
    );
  });

  test('the customer is never offered their own job', async () => {
    const pickup = await bookPickup();
    const offers = await offersFor(customer.id);
    assert.equal(
      offers.filter((o) => o.data.pickup_id === pickup.id).length,
      0,
    );
  });

  test('offers match exactly what the jobs feed would show', async () => {
    const pickup = await bookPickup();

    const feed = await nearRider.rpc('nearby_pickups', {});
    const offers = await offersFor(nearRider.id);

    const inFeed = feed.data.some((j) => j.id === pickup.id);
    const offered = offers.some((o) => o.data.pickup_id === pickup.id);
    // An offer for a job the feed then refuses to show teaches a rider to
    // ignore offers, which is worse than never sending one.
    assert.equal(offered, inFeed, 'the offer and the feed disagree');
  });
});

describe('once somebody takes it', () => {
  test('the other riders stop being offered it', async () => {
    const pickup = await bookPickup();

    // A second rider standing in the same place, so both are offered it.
    const otherRider = await createUser({
      role: 'rider',
      fullName: 'Second Near Rider',
    });
    await approveRider(otherRider.id);
    await placeRider(otherRider.id, DANSOMAN.lat, DANSOMAN.lng);

    const second = await bookPickup();
    assert.equal(
      (await offersFor(otherRider.id)).filter(
        (o) => o.data.pickup_id === second.id,
      ).length,
      1,
    );

    const claim = await nearRider.rpc('claim_pickup', {
      p_pickup_id: second.id,
    });
    assert.equal(claim.status, 200, JSON.stringify(claim.data));

    assert.equal(
      (await offersFor(otherRider.id)).filter(
        (o) => o.data.pickup_id === second.id,
      ).length,
      0,
      'a withdrawn offer must not be left there to be tapped',
    );
    // The rider who took it keeps theirs, so their own list still explains
    // how they got the job.
    assert.equal(
      (await offersFor(nearRider.id)).filter(
        (o) => o.data.pickup_id === second.id,
      ).length,
      1,
    );

    await cleanup([otherRider]);
    assert.ok(pickup.id);
  });
});

describe('a job that comes back to the pool', () => {
  test('is offered again, once, not twice', async () => {
    const pickup = await bookPickup();

    const before = await offersFor(nearRider.id);
    assert.equal(
      before.filter((o) => o.data.pickup_id === pickup.id).length,
      1,
    );

    // Put it back as an admin would when an assignment falls through.
    await serviceClient.update('pickup_requests', `id=eq.${pickup.id}`, {
      rider_id: nearRider.id,
    });
    await serviceClient.update('pickup_requests', `id=eq.${pickup.id}`, {
      rider_id: null,
      status: 'pending',
    });

    const after = await offersFor(nearRider.id);
    assert.equal(
      after.filter((o) => o.data.pickup_id === pickup.id).length,
      1,
      'a job returning to the pool must not pile up duplicate offers',
    );
  });
});

describe('what a rider can do with an offer', () => {
  test('they can read and dismiss their own', async () => {
    const pickup = await bookPickup();
    const [offer] = (await offersFor(nearRider.id)).filter(
      (o) => o.data.pickup_id === pickup.id,
    );

    const read = await nearRider.select(
      'notifications',
      `id=eq.${offer.id}&select=id,category`,
    );
    assert.equal(read.data.length, 1);

    const marked = await nearRider.update(
      'notifications',
      `id=eq.${offer.id}`,
      { read_at: new Date().toISOString() },
    );
    assert.equal(marked.status, 200, JSON.stringify(marked.data));
  });

  test('they cannot read another rider\'s offers', async () => {
    const pickup = await bookPickup();
    const theirs = await offersFor(nearRider.id);
    const [offer] = theirs.filter((o) => o.data.pickup_id === pickup.id);

    const peek = await farRider.select(
      'notifications',
      `id=eq.${offer.id}&select=id`,
    );
    assert.equal(peek.data.length, 0, 'offers are per rider');
  });
});

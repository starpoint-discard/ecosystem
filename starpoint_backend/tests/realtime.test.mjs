/**
 * Realtime, tested as a client actually uses it.
 *
 * The apps claim to stream rather than poll: the tracking map, the notification
 * bell, the payment sheet and in-pickup messaging all subscribe to postgres
 * changes. None of that was verified until now, and two things about it are
 * worth proving rather than assuming.
 *
 * First, that events arrive at all over a real websocket with a real user JWT.
 * Second, and far more important, that **row level security is enforced on the
 * stream**. If Realtime delivered rows the subscriber could not SELECT, then
 * every claim that the database is the security boundary would be false for the
 * streaming path, and a customer would receive another customer's notifications.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import { createClient as createSupabaseClient } from '@supabase/supabase-js';

import {
  SUPABASE_URL,
  ANON_KEY,
  serviceClient,
  createUser,
  approveRider,
  placeRider,
  createAddress,
  catalogIds,
  cleanup,
} from './helpers.mjs';

const DANSOMAN = { lat: 5.54, lng: -0.28 };

let customer;
let otherCustomer;
let rider;
let catalog;
let address;

/** A realtime-capable client authenticated as one of the test users. */
function realtimeClientFor(user) {
  const client = createSupabaseClient(SUPABASE_URL, ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
    realtime: { params: { eventsPerSecond: 20 } },
  });
  // The socket carries its own auth. Without this the subscriber is anon and
  // RLS correctly shows it nothing, which would make every test below pass for
  // the wrong reason.
  client.realtime.setAuth(user.token);
  return client;
}

/** Waits until the channel is actually subscribed before the trigger fires. */
function subscribeAndWait(client, { table, event = '*', filter }) {
  const received = [];
  let channel;

  const ready = new Promise((resolve, reject) => {
    channel = client.channel(`t:${table}:${Math.random().toString(36).slice(2)}`);
    channel
      .on('postgres_changes', { event, schema: 'public', table, ...(filter ? { filter } : {}) },
        (payload) => received.push(payload))
      .subscribe((status, error) => {
        if (status === 'SUBSCRIBED') resolve();
        if (status === 'CHANNEL_ERROR') reject(error ?? new Error('channel error'));
        if (status === 'TIMED_OUT') reject(new Error('subscribe timed out'));
      });
  });

  return {
    ready,
    received,
    settle: async (ms = 4000) => {
      await new Promise((r) => setTimeout(r, ms));
      await client.removeChannel(channel);
      return received;
    },
  };
}

before(async () => {
  [customer, otherCustomer, rider] = await Promise.all([
    createUser({ fullName: 'Kwabena Nto' }),
    createUser({ fullName: 'Ama Serwaa' }),
    createUser({ role: 'rider', fullName: 'Kojo Kay' }),
  ]);
  await approveRider(rider.id);
  await placeRider(rider.id, DANSOMAN.lat, DANSOMAN.lng);
  catalog = await catalogIds();
  address = await createAddress(customer, { lat: DANSOMAN.lat, lng: DANSOMAN.lng });
});

after(async () => {
  await cleanup([customer, otherCustomer, rider]);
});

describe('the connection itself', () => {
  test('a signed in user can open a realtime channel', async () => {
    const client = realtimeClientFor(customer);
    const sub = subscribeAndWait(client, { table: 'notifications' });

    await sub.ready;
    await sub.settle(500);
    // Reaching SUBSCRIBED means the websocket connected, the JWT was accepted
    // and the table is in the publication.
    assert.ok(true);
  });
});

describe('notifications stream', () => {
  test('the owner receives their own notification', async () => {
    const client = realtimeClientFor(customer);
    const sub = subscribeAndWait(client, {
      table: 'notifications',
      event: 'INSERT',
      filter: `user_id=eq.${customer.id}`,
    });
    await sub.ready;

    await serviceClient.insert('notifications', {
      user_id: customer.id,
      title: 'Realtime check',
      body: 'Delivered over the socket.',
      category: 'general',
    });

    const events = await sub.settle();
    assert.ok(events.length > 0, 'the owner should receive their notification');
    assert.equal(events[0].new.title, 'Realtime check');
  });

  test('another customer does NOT receive it', async () => {
    // The security case. Subscribing without a filter is what a careless client
    // would do; row level security has to be what stops the leak, not the
    // filter the client happened to pass.
    const client = realtimeClientFor(otherCustomer);
    const sub = subscribeAndWait(client, { table: 'notifications', event: 'INSERT' });
    await sub.ready;

    await serviceClient.insert('notifications', {
      user_id: customer.id,
      title: 'Private to Kwabena',
      body: 'Ama must never see this.',
      category: 'general',
    });

    const events = await sub.settle();
    const leaked = events.filter((e) => e.new?.user_id === customer.id);
    assert.equal(
      leaked.length,
      0,
      `realtime leaked ${leaked.length} notification(s) to the wrong user`,
    );
  });
});

describe('pickup and trip streams', () => {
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

  test('the customer sees their pickup change status live', async () => {
    const pickup = await bookAndClaim();

    const client = realtimeClientFor(customer);
    const sub = subscribeAndWait(client, {
      table: 'pickup_requests',
      event: 'UPDATE',
      filter: `id=eq.${pickup.id}`,
    });
    await sub.ready;

    await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status: 'en_route' });

    const events = await sub.settle();
    assert.ok(events.length > 0, 'the customer should see the status change');
    assert.equal(events.at(-1).new.status, 'en_route');
  });

  test('trip progress reaches the customer, which is what the map draws', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: 'ohlbBnwvaJ?_pR?_pR',
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });

    const client = realtimeClientFor(customer);
    const sub = subscribeAndWait(client, {
      table: 'trip_progress',
      filter: `pickup_id=eq.${pickup.id}`,
    });
    await sub.ready;

    await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat + 0.002,
      p_lng: DANSOMAN.lng,
      p_speed_mps: 8,
      p_pickup_id: pickup.id,
      p_distance_remaining_m: 900,
    });

    const events = await sub.settle();
    assert.ok(events.length > 0, 'the tracking map would never move without this');
  });

  test('an uninvolved customer does NOT receive trip progress', async () => {
    const pickup = await bookAndClaim();
    await rider.rpc('save_pickup_route', {
      p_pickup_id: pickup.id,
      p_geometry: 'ohlbBnwvaJ?_pR?_pR',
      p_distance_m: 2400,
      p_duration_s: 420,
      p_origin_lat: DANSOMAN.lat,
      p_origin_lng: DANSOMAN.lng,
    });

    // No filter, so only RLS can stop this: a rider's live position is
    // location data about a named customer's home.
    const client = realtimeClientFor(otherCustomer);
    const sub = subscribeAndWait(client, { table: 'trip_progress' });
    await sub.ready;

    await rider.rpc('push_rider_position', {
      p_lat: DANSOMAN.lat + 0.004,
      p_lng: DANSOMAN.lng,
      p_speed_mps: 9,
      p_pickup_id: pickup.id,
      p_distance_remaining_m: 700,
    });

    const events = await sub.settle();
    const leaked = events.filter((e) => e.new?.pickup_id === pickup.id);
    assert.equal(leaked.length, 0, 'realtime leaked another customer trip position');
  });

  test('an uninvolved customer does NOT receive pickup updates', async () => {
    const pickup = await bookAndClaim();

    const client = realtimeClientFor(otherCustomer);
    const sub = subscribeAndWait(client, { table: 'pickup_requests', event: 'UPDATE' });
    await sub.ready;

    await rider.update('pickup_requests', `id=eq.${pickup.id}`, { status: 'en_route' });

    const events = await sub.settle();
    const leaked = events.filter((e) => e.new?.id === pickup.id);
    assert.equal(leaked.length, 0, 'realtime leaked another customer pickup');
  });
});

describe('payment settlement stream', () => {
  test('the payer learns their payment settled without polling', async () => {
    // This is what the Confirm payment sheet waits on. Without it the sheet
    // sits on "Waiting for approval" forever after a successful charge, and the
    // customer concludes the payment failed and pays again.
    const walletRes = await customer.insert('payment_methods', {
      user_id: customer.id,
      provider: 'mtn',
      phone: '+233547499601',
      account_name: 'Kwabena Nto',
    });
    const wallet = walletRes.data[0];

    const booked = await customer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'mobile_money',
    });
    const payment = await customer.rpc('begin_payment', {
      p_pickup_id: booked.data.id,
      p_payment_method_id: wallet.id,
    });
    assert.equal(payment.status, 200, JSON.stringify(payment.data));

    const client = realtimeClientFor(customer);
    const sub = subscribeAndWait(client, {
      table: 'payments',
      event: 'UPDATE',
      filter: `id=eq.${payment.data.id}`,
    });
    await sub.ready;

    // The payment service settles it, exactly as the Edge Function would.
    await serviceClient.rpc('settle_payment', {
      p_payment_id: payment.data.id,
      p_success: true,
      p_provider: 'stub',
      p_provider_reference: `rt_${payment.data.id}`,
    });

    const events = await sub.settle();
    assert.ok(events.length > 0, 'the payment sheet would hang forever without this');
    assert.equal(events.at(-1).new.status, 'paid');
  });

  test('another customer does NOT receive the settlement', async () => {
    const client = realtimeClientFor(otherCustomer);
    const sub = subscribeAndWait(client, { table: 'payments', event: 'UPDATE' });
    await sub.ready;

    const mine = await serviceClient.select(
      'payments',
      `user_id=eq.${customer.id}&select=id&limit=1`,
    );
    if (mine.data.length) {
      await serviceClient.rpc('settle_payment', {
        p_payment_id: mine.data[0].id,
        p_success: true,
        p_provider: 'stub',
      });
    }

    const events = await sub.settle();
    const leaked = events.filter((e) => e.new?.user_id === customer.id);
    assert.equal(leaked.length, 0, 'realtime leaked another customer payment');
  });
});

describe('messaging stream', () => {
  test('the rider receives a message from the customer on their job', async () => {
    const booked = await customer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    const client = realtimeClientFor(rider);
    const sub = subscribeAndWait(client, {
      table: 'messages',
      event: 'INSERT',
      filter: `pickup_id=eq.${booked.data.id}`,
    });
    await sub.ready;

    const sent = await customer.insert('messages', {
      pickup_id: booked.data.id,
      sender_id: customer.id,
      body: 'I am at the gate.',
    });
    assert.equal(sent.status, 201, JSON.stringify(sent.data));

    const events = await sub.settle();
    assert.ok(events.length > 0, 'the rider should receive the message live');
    assert.equal(events[0].new.body, 'I am at the gate.');
  });

  test('an uninvolved customer does NOT receive job messages', async () => {
    const booked = await customer.rpc('create_pickup', {
      p_address_id: address.id,
      p_waste_type_id: catalog.wasteType.id,
      p_bin_size_id: catalog.binSize.id,
      p_scheduled_for: new Date(Date.now() + 3600_000).toISOString(),
      p_payment_method: 'cash_on_pickup',
    });
    await rider.rpc('claim_pickup', { p_pickup_id: booked.data.id });

    const client = realtimeClientFor(otherCustomer);
    const sub = subscribeAndWait(client, { table: 'messages', event: 'INSERT' });
    await sub.ready;

    await customer.insert('messages', {
      pickup_id: booked.data.id,
      sender_id: customer.id,
      body: 'Private to this job.',
    });

    const events = await sub.settle();
    const leaked = events.filter((e) => e.new?.pickup_id === booked.data.id);
    assert.equal(leaked.length, 0, 'realtime leaked a private job conversation');
  });
});

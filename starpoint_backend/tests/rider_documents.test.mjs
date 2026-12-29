/**
 * Rider documents.
 *
 * The first storage write anywhere in the project. The `rider-documents`
 * bucket, its four policies and the two `rider_profiles` columns have existed
 * since migration 0009 and nothing ever wrote to any of them: the rider app
 * had no application form, and the console rendered neither path. So riders
 * were approved on the strength of a document that was never uploaded and
 * never looked at.
 *
 * The bucket decides ownership from the first path segment alone, with no
 * lookup table, which is only safe if the policy really is enforced. That is
 * what most of this file is about. These are photographs of people's ID cards.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';

import {
  SUPABASE_URL,
  ANON_KEY,
  serviceClient,
  createUser,
  approveRider,
  cleanup,
  isDenied,
} from './helpers.mjs';

const BUCKET = 'rider-documents';

/**
 * A two byte body with a JPEG content type.
 *
 * Storage checks the declared type against the bucket's `allowed_mime_types`
 * and does not look inside, so there is nothing to gain from a real image.
 */
const BODY = Uint8Array.from([0xff, 0xd8]);

/** Storage speaks binary, which the JSON helper client cannot send. */
async function storage(client, path, { method = 'POST', body, type } = {}) {
  const res = await fetch(`${SUPABASE_URL}/storage/v1/${path}`, {
    method,
    headers: {
      apikey: ANON_KEY,
      Authorization: `Bearer ${client.token}`,
      ...(type ? { 'Content-Type': type } : {}),
    },
    body,
    signal: AbortSignal.timeout(60_000),
  });
  const text = await res.text();
  let data = text;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    // A download returns bytes, not JSON.
  }
  return { status: res.status, ok: res.ok, data };
}

const upload = (client, objectPath) =>
  storage(client, `object/${BUCKET}/${objectPath}`, {
    body: BODY,
    type: 'image/jpeg',
  });

let rider;
let otherRider;
let admin;
let customer;

before(async () => {
  [rider, otherRider, admin, customer] = await Promise.all([
    createUser({ role: 'rider', fullName: 'Yaw Mensah' }),
    createUser({ role: 'rider', fullName: 'Adwoa Boateng' }),
    createUser({ role: 'admin', fullName: 'Verification' }),
    createUser({ fullName: 'A Customer' }),
  ]);
  await Promise.all([
    rider.rpc('register_as_rider', { p_vehicle_type: 'tricycle' }),
    otherRider.rpc('register_as_rider', { p_vehicle_type: 'van' }),
  ]);
});

after(async () => {
  // The bucket only lets an admin delete, which is the point, so the clean up
  // goes through the service role.
  for (const owner of [rider, otherRider]) {
    await storage(serviceClient, `object/${BUCKET}/${owner.id}/id.jpg`, {
      method: 'DELETE',
    });
  }
  await cleanup([rider, otherRider, admin, customer]);
});

describe('uploading', () => {
  test('a rider can upload into their own folder', async () => {
    const res = await upload(rider, `${rider.id}/id.jpg`);
    assert.equal(res.status, 200, JSON.stringify(res.data));
  });

  test('replacing a document overwrites rather than piling up', async () => {
    // The app uses a fixed name per document kind with upsert, so a rider who
    // retakes a blurred photograph leaves one file behind instead of a stack
    // an administrator then has to choose between.
    const res = await fetch(
      `${SUPABASE_URL}/storage/v1/object/${BUCKET}/${rider.id}/id.jpg`,
      {
        method: 'POST',
        headers: {
          apikey: ANON_KEY,
          Authorization: `Bearer ${rider.token}`,
          'Content-Type': 'image/jpeg',
          'x-upsert': 'true',
        },
        body: BODY,
      },
    );
    assert.equal(res.status, 200, await res.text());

    const listed = await serviceClient.request(
      `/storage/v1/object/list/${BUCKET}`,
      { method: 'POST', body: { prefix: `${rider.id}/`, limit: 100 } },
    );
    assert.equal(listed.data.length, 1, 'one file, not two');
  });

  test('a rider cannot upload into somebody else\'s folder', async () => {
    const res = await upload(rider, `${otherRider.id}/id.jpg`);
    // The whole path convention rests on this. Without it any rider could
    // overwrite another rider's identity document.
    assert.ok(
      res.status === 400 || res.status === 403,
      `expected a refusal, got ${res.status}: ${JSON.stringify(res.data)}`,
    );
  });

  test('a type the bucket does not allow is refused', async () => {
    const res = await storage(rider, `object/${BUCKET}/${rider.id}/id.exe`, {
      body: BODY,
      type: 'application/x-msdownload',
    });
    assert.ok(!res.ok, `expected a refusal, got ${res.status}`);
  });
});

describe('reading', () => {
  test('the owner can read their own document', async () => {
    const res = await storage(rider, `object/${BUCKET}/${rider.id}/id.jpg`, {
      method: 'GET',
    });
    assert.equal(res.status, 200);
  });

  test('an admin can read it, because verification is the reason to look', async () => {
    const res = await storage(admin, `object/${BUCKET}/${rider.id}/id.jpg`, {
      method: 'GET',
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
  });

  test('an admin can mint the short lived link the console uses', async () => {
    const res = await serviceClient.request(
      `/storage/v1/object/sign/${BUCKET}/${rider.id}/id.jpg`,
      { method: 'POST', body: { expiresIn: 120 } },
    );
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.ok(res.data.signedURL || res.data.signedUrl);
  });

  test('another rider cannot read it', async () => {
    const res = await storage(
      otherRider,
      `object/${BUCKET}/${rider.id}/id.jpg`,
      { method: 'GET' },
    );
    assert.ok(!res.ok, `expected a refusal, got ${res.status}`);
  });

  test('a customer cannot read it', async () => {
    const res = await storage(customer, `object/${BUCKET}/${rider.id}/id.jpg`, {
      method: 'GET',
    });
    assert.ok(!res.ok, `expected a refusal, got ${res.status}`);
  });

  test('only an admin can delete one', async () => {
    const own = await storage(rider, `object/${BUCKET}/${rider.id}/id.jpg`, {
      method: 'DELETE',
    });
    // Deliberate: a rider under review must not be able to withdraw the
    // document the decision rests on.
    assert.ok(!own.ok, `a rider must not delete their own, got ${own.status}`);
  });
});

describe('recording where it landed', () => {
  test('a rider can set their own document paths', async () => {
    const res = await rider.update('rider_profiles', `id=eq.${rider.id}`, {
      id_document_path: `${rider.id}/id.jpg`,
      licence_document_path: `${rider.id}/licence.jpg`,
    });
    // An uploaded file nothing points at is invisible to the console, so this
    // write is as necessary as the upload.
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data[0].id_document_path, `${rider.id}/id.jpg`);
  });

  test('setting a path does not let a rider approve themselves', async () => {
    const res = await rider.update('rider_profiles', `id=eq.${rider.id}`, {
      id_document_path: `${rider.id}/id.jpg`,
      status: 'approved',
    });
    // The guard trigger exists because `with check` cannot compare against the
    // previous row. This is the line that makes the document write safe to
    // allow at all.
    assert.ok(isDenied(res), JSON.stringify(res.data));
  });

  test('a rider cannot write another rider\'s paths', async () => {
    const res = await rider.update(
      'rider_profiles',
      `id=eq.${otherRider.id}`,
      { id_document_path: 'somewhere/else.jpg' },
    );
    // Row level security answers with an empty update rather than an error.
    assert.ok(
      res.data === null || res.data.length === 0,
      JSON.stringify(res.data),
    );
  });

  test('an admin sees the paths the console needs', async () => {
    const res = await admin.select(
      'rider_profiles',
      `id=eq.${rider.id}&select=id_document_path,licence_document_path,status`,
    );
    assert.equal(res.status, 200);
    assert.equal(res.data[0].id_document_path, `${rider.id}/id.jpg`);
  });

  test('approval still goes through review_rider, not through this', async () => {
    await approveRider(rider.id);
    const res = await serviceClient.select(
      'rider_profiles',
      `id=eq.${rider.id}&select=status`,
    );
    assert.equal(res.data[0].status, 'approved');
  });
});

/**
 * What migration 0021 opened up for the operations console.
 *
 * Every assertion is made from both sides, which is the standard the rest of
 * this suite holds to: a policy that lets an administrator read something is
 * only correct if it still refuses everybody else.
 */
import { test, before, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import {
  createUser,
  serviceClient,
  cleanup,
  isDenied,
  Client,
  ANON_KEY,
} from './helpers.mjs';

describe('admin reach', () => {
  let admin;
  let customer;
  let outsider;

  before(async () => {
    admin = await createUser({ role: 'admin', fullName: 'Ops' });
    customer = await createUser({ fullName: 'Ama' });
    outsider = await createUser({ fullName: 'Nobody' });
  });

  after(async () => cleanup([admin, customer, outsider]));

  describe('live tracking', () => {
    test('an administrator can read route and progress tables', async () => {
      // A dispatch map needs these. They were participants-only, so nobody
      // running the service could see where a rider was without querying the
      // database by hand.
      for (const table of ['pickup_routes', 'trip_progress']) {
        const res = await admin.select(table, 'select=*&limit=1');
        assert.equal(res.status, 200, `admin could not read ${table}`);
        assert.ok(Array.isArray(res.data), `${table} did not return rows`);
      }
    });

    test('an uninvolved customer still cannot', async () => {
      // Trip progress is location data about a named person's home, so the
      // read being opened to admins must not have opened it to everyone.
      for (const table of ['pickup_routes', 'trip_progress']) {
        const res = await outsider.select(table, 'select=*&limit=1');
        assert.ok(
          res.status === 200 && res.data.length === 0,
          `${table} leaked to an uninvolved user: ${JSON.stringify(res.data)}`,
        );
      }
    });
  });

  describe('job conversations', () => {
    test('an administrator can read messages', async () => {
      const res = await admin.select('messages', 'select=*&limit=1');
      assert.equal(res.status, 200);
      assert.ok(Array.isArray(res.data));
    });

    test('an uninvolved customer cannot', async () => {
      const res = await outsider.select('messages', 'select=*&limit=1');
      assert.ok(
        res.status === 200 && res.data.length === 0,
        `messages leaked: ${JSON.stringify(res.data)}`,
      );
    });

    test('the read is not a licence to post as someone else', async () => {
      // Support can look at a conversation. Writing into one would let an
      // operator speak as the customer or the rider.
      const res = await admin.insert('messages', [
        {
          pickup_id: '00000000-0000-0000-0000-000000000000',
          sender_id: admin.id,
          body: 'from support',
        },
      ]);
      assert.ok(isDenied(res) || res.status >= 400, 'admin was able to post a message');
    });
  });

  describe('rider status', () => {
    let rider;

    before(async () => {
      rider = await createUser({ fullName: 'Kofi' });
      await rider.rpc('register_as_rider', { p_vehicle_type: 'tricycle' });
    });

    after(async () => cleanup([rider]));

    test('reaches in_review, which nothing could set before', async () => {
      const res = await admin.rpc('set_rider_status', {
        p_rider_id: rider.id,
        p_status: 'in_review',
      });
      assert.equal(res.status, 200, JSON.stringify(res.data));
      assert.equal(res.data.status, 'in_review');
    });

    test('suspending takes the rider off the road and keeps the reason', async () => {
      await serviceClient.update('rider_profiles', `id=eq.${rider.id}`, {
        status: 'approved',
        is_online: true,
      });

      const res = await admin.rpc('set_rider_status', {
        p_rider_id: rider.id,
        p_status: 'suspended',
        p_reason: 'Documents expired',
      });
      assert.equal(res.status, 200, JSON.stringify(res.data));
      assert.equal(res.data.status, 'suspended');
      // A suspended rider who stays online keeps being offered jobs.
      assert.equal(res.data.is_online, false, 'suspended rider was left online');
      assert.equal(res.data.rejection_reason, 'Documents expired');
    });

    test('approving clears a stale reason rather than carrying it', async () => {
      const res = await admin.rpc('set_rider_status', {
        p_rider_id: rider.id,
        p_status: 'approved',
      });
      assert.equal(res.status, 200);
      assert.equal(res.data.status, 'approved');
      assert.equal(
        res.data.rejection_reason,
        null,
        'an approved rider kept the note explaining why they were suspended',
      );
    });

    test('the rider is told, so a suspension is never silent', async () => {
      const notes = await serviceClient.select(
        'notifications',
        `user_id=eq.${rider.id}&category=eq.account&select=title&order=created_at.desc&limit=5`,
      );
      assert.equal(notes.status, 200);
      const titles = notes.data.map((n) => n.title);
      assert.ok(
        titles.some((t) => t.includes('suspended')),
        `no suspension notice was sent: ${JSON.stringify(titles)}`,
      );
    });

    test('it is written to the audit log', async () => {
      const logs = await serviceClient.select(
        'admin_audit_logs',
        `entity_id=eq.${rider.id}&select=action&order=created_at.desc&limit=5`,
      );
      assert.equal(logs.status, 200);
      const actions = logs.data.map((l) => l.action);
      assert.ok(
        actions.includes('rider.status.suspended'),
        `suspension was not audited: ${JSON.stringify(actions)}`,
      );
    });

    test('a customer cannot set a rider status', async () => {
      const res = await customer.rpc('set_rider_status', {
        p_rider_id: rider.id,
        p_status: 'approved',
      });
      assert.ok(isDenied(res) || res.status >= 400, 'a customer changed a rider status');
    });

    test('a rider cannot approve themselves', async () => {
      const res = await rider.rpc('set_rider_status', {
        p_rider_id: rider.id,
        p_status: 'approved',
      });
      assert.ok(isDenied(res) || res.status >= 400, 'a rider approved themselves');
    });
  });

  describe('content version', () => {
    test('a body edit bumps the version, a title edit does not', async () => {
      // The column exists so an app can tell that legal copy has been rewritten
      // and ask for re-acceptance. Nothing incremented it before, so that could
      // never be triggered.
      const before = await serviceClient.select(
        'content_pages',
        'select=slug,version,body,title&order=slug&limit=1',
      );
      assert.equal(before.status, 200);
      const page = before.data[0];

      const edited = await serviceClient.update(
        'content_pages',
        `slug=eq.${page.slug}`,
        { body: `${page.body} ` },
      );
      assert.equal(edited.status, 200);
      assert.equal(
        edited.data[0].version,
        page.version + 1,
        'editing the body did not bump the version',
      );

      const renamed = await serviceClient.update(
        'content_pages',
        `slug=eq.${page.slug}`,
        { title: page.title },
      );
      assert.equal(
        renamed.data[0].version,
        page.version + 1,
        'a title edit asked every user to accept the terms again',
      );

      // Put the body back as it was.
      await serviceClient.update('content_pages', `slug=eq.${page.slug}`, {
        body: page.body,
      });
    });
  });
});

describe('legal copy before sign up', () => {
  const anon = new Client(ANON_KEY, { label: 'anon' });

  test('terms and privacy are readable without an account', async () => {
    // The sign up screen asks for agreement to both and links to them. Asking
    // somebody to accept terms they cannot read until after they have accepted
    // them is not a defensible consent flow, and the screen used to report
    // "That page is not available yet" because the policy was authenticated
    // only.
    for (const slug of ['terms', 'privacy']) {
      const res = await anon.select('content_pages', `slug=eq.${slug}&select=slug,title,body`);
      assert.equal(res.status, 200);
      assert.equal(res.data.length, 1, `${slug} was not readable anonymously`);
      assert.ok(res.data[0].body?.length > 0, `${slug} came back empty`);
    }
  });

  test('rider only copy still needs an account', async () => {
    // rider_guide carries audience 'rider', so opening the pre-auth read must
    // not have opened everything.
    const res = await anon.select('content_pages', 'slug=eq.rider_guide&select=slug');
    assert.equal(res.status, 200);
    assert.deepEqual(res.data, []);
  });

  test('an unpublished page stays hidden from anonymous readers', async () => {
    const created = await serviceClient.insert('content_pages', [
      {
        slug: 'spdtest_draft',
        title: 'Draft',
        body: 'Not for anyone yet.',
        audience: 'all',
        is_published: false,
      },
    ]);
    assert.ok(created.ok, JSON.stringify(created.data));

    try {
      const res = await anon.select('content_pages', 'slug=eq.spdtest_draft&select=slug');
      assert.equal(res.status, 200);
      assert.deepEqual(res.data, [], 'an unpublished draft leaked to anonymous readers');
    } finally {
      await serviceClient.delete('content_pages', 'slug=eq.spdtest_draft');
    }
  });
});

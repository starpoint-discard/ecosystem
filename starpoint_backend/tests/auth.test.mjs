/**
 * Auth flow against the live project.
 *
 * Covers what the apps actually do at sign up and sign in: the profile trigger,
 * the role it assigns, password policy enforcement, session refresh, and the
 * terms gate. The emailed confirmation code cannot be read from here, so the
 * confirmation step is exercised by creating the user confirmed and asserting
 * that an unconfirmed one cannot sign in.
 */
import { test, after, describe } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { Client, serviceClient, createUser, cleanup, ANON_KEY } from './helpers.mjs';

const created = [];

/** Signs up the way the app does: through the public endpoint, unconfirmed. */
async function signUpViaApp({ email, password, fullName, phone }) {
  return new Client(ANON_KEY).request('/auth/v1/signup', {
    method: 'POST',
    body: { email, password, data: { full_name: fullName, ...(phone ? { phone } : {}) } },
  });
}

/**
 * Supabase's built in email service allows two messages per hour and the limit
 * cannot be raised without custom SMTP. Sign up sends a confirmation email, so
 * a suite that exercises sign up will exhaust it within one run.
 *
 * These tests assert real behaviour and are worth keeping, so rather than
 * deleting them or pretending they passed, a rate limited run is reported as
 * skipped with the reason stated. Configure custom SMTP and they all execute.
 */
function skipIfEmailRateLimited(t, res) {
  const body = JSON.stringify(res.data ?? '');
  // Supabase surfaces this cap under several shapes depending on which limiter
  // trips first, so matching only one of them makes the suite flaky: it passed
  // on one run and failed on the next for the same environmental reason.
  const rateLimited =
    res.status === 429 ||
    /rate.?limit|too many requests|email_send/i.test(body);

  if (rateLimited) {
    t.skip(
      'Supabase built in email is capped at 2 per hour. Configure custom SMTP to run this.',
    );
    return true;
  }
  return false;
}

function signIn(email, password) {
  return new Client(ANON_KEY).request('/auth/v1/token?grant_type=password', {
    method: 'POST',
    body: { email, password },
  });
}

after(async () => {
  await cleanup(created);
});

describe('sign up', () => {
  test('creates a profile with the name and phone from sign up metadata', async (t) => {
    const email = `spdtest_${randomUUID()}@example.com`;
    const res = await signUpViaApp({
      email,
      password: 'Password123',
      fullName: 'Kwabena Nto',
      phone: '+233547499601',
    });
    if (skipIfEmailRateLimited(t, res)) return;
    assert.ok(res.ok, JSON.stringify(res.data));

    const id = res.data.id ?? res.data.user?.id;
    created.push({ id });

    const profile = await serviceClient.select(
      'profiles',
      `id=eq.${id}&select=full_name,phone,role,is_active,accepted_terms_at`,
    );
    assert.equal(profile.data.length, 1, 'the trigger should have created a profile');
    assert.equal(profile.data[0].full_name, 'Kwabena Nto');
    assert.equal(profile.data[0].phone, '+233547499601');
    assert.equal(profile.data[0].is_active, true);
    assert.equal(profile.data[0].accepted_terms_at, null, 'terms start unaccepted');
  });

  test('always assigns the user role, whatever the client claims', async (t) => {
    const email = `spdtest_${randomUUID()}@example.com`;
    // A client can put anything in user metadata, so the trigger must ignore it.
    const res = await new Client(ANON_KEY).request('/auth/v1/signup', {
      method: 'POST',
      body: {
        email,
        password: 'Password123',
        data: { full_name: 'Sneaky', role: 'admin', is_active: true },
      },
    });
    if (skipIfEmailRateLimited(t, res)) return;
    assert.ok(res.ok, JSON.stringify(res.data));

    const id = res.data.id ?? res.data.user?.id;
    created.push({ id });

    const profile = await serviceClient.select('profiles', `id=eq.${id}&select=role`);
    assert.equal(profile.data[0].role, 'user', 'sign up metadata must never set the role');
  });

  test('rejects a password below the configured policy', async () => {
    for (const password of ['short1A', 'alllowercase1', 'ALLUPPERCASE1', 'NoDigitsHere']) {
      const res = await signUpViaApp({
        email: `spdtest_${randomUUID()}@example.com`,
        password,
        fullName: 'Weak Password',
      });
      assert.ok(!res.ok, `"${password}" should have been refused`);
      assert.match(JSON.stringify(res.data), /password/i);
    }
  });

  test('rejects a phone number the database would not accept', async (t) => {
    const email = `spdtest_${randomUUID()}@example.com`;
    const res = await signUpViaApp({
      email,
      password: 'Password123',
      fullName: 'Bad Phone',
      phone: '0547499601',
    });
    if (skipIfEmailRateLimited(t, res)) return;
    // The trigger writes the raw metadata, so the check constraint rejects it
    // and the whole sign up fails rather than creating an orphaned auth user.
    // Either outcome is acceptable; what must not happen is a bad row landing.
    if (res.ok) {
      const id = res.data.id ?? res.data.user?.id;
      created.push({ id });
      const profile = await serviceClient.select('profiles', `id=eq.${id}&select=phone`);
      if (profile.data.length) {
        assert.match(
          profile.data[0].phone ?? '',
          /^\+233[0-9]{9}$/,
          'a stored phone must always be E.164',
        );
      }
    }
  });
});

describe('sign in', () => {
  test('an unconfirmed account cannot sign in', async (t) => {
    const email = `spdtest_${randomUUID()}@example.com`;
    const password = 'Password123';
    const signUp = await signUpViaApp({ email, password, fullName: 'Unconfirmed' });
    if (skipIfEmailRateLimited(t, signUp)) return;
    assert.ok(signUp.ok, JSON.stringify(signUp.data));
    created.push({ id: signUp.data.id ?? signUp.data.user?.id });

    const res = await signIn(email, password);
    assert.ok(!res.ok, 'sign in should be refused before the email is confirmed');
    assert.match(JSON.stringify(res.data), /confirm/i);
  });

  test('a confirmed account signs in and receives a refreshable session', async () => {
    const user = await createUser({ fullName: 'Confirmed User' });
    created.push(user);

    const res = await signIn(user.email, user.password);
    assert.ok(res.ok, JSON.stringify(res.data));
    assert.ok(res.data.access_token, 'expected an access token');
    assert.ok(res.data.refresh_token, 'expected a refresh token');

    const refreshed = await new Client(ANON_KEY).request(
      '/auth/v1/token?grant_type=refresh_token',
      { method: 'POST', body: { refresh_token: res.data.refresh_token } },
    );
    assert.ok(refreshed.ok, 'the session should refresh');
    assert.ok(refreshed.data.access_token);
  });

  test('a wrong password is refused', async () => {
    const user = await createUser({ fullName: 'Right User' });
    created.push(user);

    const res = await signIn(user.email, 'WrongPassword1');
    assert.ok(!res.ok);
    assert.match(JSON.stringify(res.data), /invalid/i);
  });

  test('an unknown address is refused without revealing that it is unknown', async () => {
    const res = await signIn(`spdtest_${randomUUID()}@example.com`, 'Password123');
    assert.ok(!res.ok);
    // The message must not distinguish "no such user" from "wrong password",
    // or it becomes an account enumeration oracle.
    assert.match(JSON.stringify(res.data), /invalid/i);
  });
});

describe('profile and terms', () => {
  test('a signed in user reads and edits their own profile', async () => {
    const user = await createUser({ fullName: 'Editable User' });
    created.push(user);

    const read = await user.select('profiles', `id=eq.${user.id}&select=full_name`);
    assert.equal(read.data[0].full_name, 'Editable User');

    const updated = await user.update('profiles', `id=eq.${user.id}`, {
      full_name: 'Renamed User',
    });
    assert.equal(updated.status, 200);
    assert.equal(updated.data[0].full_name, 'Renamed User');
  });

  test('accepting the terms is recorded on the profile', async () => {
    const user = await createUser({ fullName: 'Terms User' });
    created.push(user);

    const before = await user.select('profiles', `id=eq.${user.id}&select=accepted_terms_at`);
    assert.equal(before.data[0].accepted_terms_at, null);

    const accepted = await user.update('profiles', `id=eq.${user.id}`, {
      accepted_terms_at: new Date().toISOString(),
    });
    assert.equal(accepted.status, 200);
    assert.ok(accepted.data[0].accepted_terms_at, 'acceptance should be stored');
  });

  test('signing out invalidates the refresh token', async () => {
    const user = await createUser({ fullName: 'Signing Out' });
    created.push(user);

    const session = await signIn(user.email, user.password);
    assert.ok(session.ok);

    const client = new Client(session.data.access_token);
    const out = await client.request('/auth/v1/logout', { method: 'POST' });
    assert.ok(out.status === 204 || out.ok, `logout returned ${out.status}`);

    const reuse = await new Client(ANON_KEY).request(
      '/auth/v1/token?grant_type=refresh_token',
      { method: 'POST', body: { refresh_token: session.data.refresh_token } },
    );
    assert.ok(!reuse.ok, 'a revoked refresh token must not mint a new session');
  });
});

describe('rider onboarding', () => {
  test('register_as_rider creates a pending rider and promotes the role', async () => {
    const user = await createUser({ fullName: 'Applicant' });
    created.push(user);

    const res = await user.rpc('register_as_rider', {
      p_vehicle_type: 'tricycle',
      p_vehicle_registration: 'GT-1234-24',
      p_licence_number: 'DL-99887',
    });
    assert.equal(res.status, 200, JSON.stringify(res.data));
    assert.equal(res.data.status, 'pending', 'applying must never self approve');

    const profile = await serviceClient.select('profiles', `id=eq.${user.id}&select=role`);
    assert.equal(profile.data[0].role, 'rider');
  });

  test('applying twice updates the application rather than failing', async () => {
    const user = await createUser({ fullName: 'Reapplicant' });
    created.push(user);

    await user.rpc('register_as_rider', { p_vehicle_type: 'tricycle' });
    const second = await user.rpc('register_as_rider', { p_vehicle_type: 'van' });
    assert.equal(second.status, 200, JSON.stringify(second.data));
    assert.equal(second.data.vehicle_type, 'van');
    assert.equal(second.data.status, 'pending');
  });

  test('an unknown vehicle type is refused', async () => {
    const user = await createUser({ fullName: 'Odd Vehicle' });
    created.push(user);

    const res = await user.rpc('register_as_rider', { p_vehicle_type: 'helicopter' });
    assert.ok(res.status >= 400, 'the check constraint should reject it');
  });
});

describe('content pages', () => {
  test('a signed in user reads the published legal pages', async () => {
    const user = await createUser({ fullName: 'Reader' });
    created.push(user);

    const res = await user.select('content_pages', 'select=slug,title,audience&order=slug');
    assert.equal(res.status, 200);
    const slugs = res.data.map((p) => p.slug);
    for (const required of ['terms', 'privacy', 'about_us', 'learn_more']) {
      assert.ok(slugs.includes(required), `missing content page: ${required}`);
    }
  });

  test('rider only content is hidden from a customer', async () => {
    const customer = await createUser({ fullName: 'Just A Customer' });
    created.push(customer);

    const res = await customer.select('content_pages', 'slug=eq.rider_guide&select=slug');
    assert.equal(res.data.length, 0, 'the rider guide must not reach a customer');
  });

  test('a customer cannot edit legal copy', async () => {
    const user = await createUser({ fullName: 'Not An Editor' });
    created.push(user);

    const res = await user.update('content_pages', 'slug=eq.terms', { body: 'You owe us money' });
    assert.ok(res.status >= 400 || res.data?.length === 0);
  });
});

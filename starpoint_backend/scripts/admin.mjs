#!/usr/bin/env node
/**
 * Administrator accounts.
 *
 *   node scripts/admin.mjs list
 *   node scripts/admin.mjs create <email> [password]
 *   node scripts/admin.mjs invite <email>          create, then email a set-password link
 *   node scripts/admin.mjs promote <email>         an existing customer becomes an admin
 *   node scripts/admin.mjs revoke <email>          back to an ordinary user
 *
 * There is deliberately no way to do this from any of the three apps. The sign
 * up trigger writes `role = 'user'` unconditionally and ignores client supplied
 * metadata, because anything else would let a stranger grant themselves the
 * operations console during sign up. Elevating a role therefore requires the
 * service role key, which only ever lives on a machine you control. That is the
 * whole reason this script exists rather than a button somewhere.
 *
 * `promote` is usually the right command for a real person: they sign up in the
 * normal way, then you grant the role. `create` exists for the first admin,
 * when there is nobody to grant it to yet.
 */
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';

const BACKEND_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const REPO_ROOT = resolve(BACKEND_ROOT, '..');

function loadEnv() {
  const out = {};
  const file = resolve(REPO_ROOT, '.env');
  if (existsSync(file)) {
    for (const raw of readFileSync(file, 'utf8').split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#')) continue;
      const eq = line.indexOf('=');
      if (eq > 0) out[line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
    }
  }
  return { ...out, ...process.env };
}

const env = loadEnv();
const URL_BASE = env.SUPABASE_URL;
const SERVICE_KEY = env.SUPABASE_SERVICE_ROLE_KEY;

if (!URL_BASE || !SERVICE_KEY) {
  console.error(
    'Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY in .env. See .env.example.',
  );
  process.exit(1);
}

const log = (...a) => console.log('[admin]', ...a);

async function api(path, { method = 'GET', body, headers = {} } = {}) {
  const res = await fetch(`${URL_BASE}${path}`, {
    method,
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      'Content-Type': 'application/json',
      ...headers,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(30_000),
  });
  const text = await res.text();
  const data = text ? JSON.parse(text) : null;
  if (!res.ok) {
    throw new Error(
      `${method} ${path} failed (${res.status}): ${JSON.stringify(data)}`,
    );
  }
  return data;
}

/**
 * A password that satisfies any reasonable policy without a human choosing it.
 *
 * Built from a character set with the ambiguous glyphs removed, because this is
 * read off a screen and typed by hand at least once, and confusing O with 0 at
 * that point is a support call.
 */
function generatePassword(length = 20) {
  const alphabet =
    'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%^*-_=+';
  const bytes = randomBytes(length);
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join('');
}

/** Finds an auth user by email, or null. */
async function findAuthUser(email) {
  const encoded = encodeURIComponent(email);
  const data = await api(`/auth/v1/admin/users?filter=${encoded}`);
  const users = data.users ?? [];
  // The filter is a fuzzy match, so an exact comparison still has to happen
  // here or "sam@x.com" could return "sammy@x.com" and promote the wrong person.
  return (
    users.find((u) => (u.email ?? '').toLowerCase() === email.toLowerCase()) ??
    null
  );
}

async function setRole(id, role) {
  await api(`/rest/v1/profiles?id=eq.${id}`, {
    method: 'PATCH',
    body: { role },
    headers: { Prefer: 'return=minimal' },
  });
}

async function profileFor(id) {
  const rows = await api(
    `/rest/v1/profiles?id=eq.${id}&select=id,email,full_name,role,is_active`,
  );
  return rows[0] ?? null;
}

// ---------------------------------------------------------------------------
// Commands
// ---------------------------------------------------------------------------

async function list() {
  const rows = await api(
    '/rest/v1/profiles?role=eq.admin&select=email,full_name,is_active,created_at&order=created_at',
  );
  if (rows.length === 0) {
    log('No administrators yet. Run: node scripts/admin.mjs create <email>');
    return;
  }
  log(`${rows.length} administrator${rows.length === 1 ? '' : 's'}:`);
  for (const row of rows) {
    const name = row.full_name || '(no name)';
    const state = row.is_active ? '' : '  [DEACTIVATED]';
    console.log(`  ${row.email}  ${name}${state}`);
  }
}

async function create(email, suppliedPassword) {
  if (!email) throw new Error('Usage: node scripts/admin.mjs create <email>');

  const existing = await findAuthUser(email);
  if (existing) {
    // Creating over an existing account would either fail or, worse, look like
    // it worked while leaving the old password in place.
    throw new Error(
      `${email} already has an account. Use "promote ${email}" instead.`,
    );
  }

  const password = suppliedPassword ?? generatePassword();

  const user = await api('/auth/v1/admin/users', {
    method: 'POST',
    body: {
      email,
      password,
      // Confirmed on creation: an operator who cannot get into the console
      // because they are waiting for an email is a bad first five minutes, and
      // you are the one creating this account.
      email_confirm: true,
      user_metadata: { full_name: 'Administrator' },
    },
  });

  await setRole(user.id, 'admin');
  const profile = await profileFor(user.id);
  if (profile?.role !== 'admin') {
    throw new Error('The account was created but the role did not stick.');
  }

  log(`Created administrator ${email}`);
  console.log('');
  console.log(`  Email     ${email}`);
  if (!suppliedPassword) console.log(`  Password  ${password}`);
  console.log('');
  console.log('  Change this password after the first sign in. It is sitting');
  console.log('  in your terminal history until you do.');
}

async function invite(email) {
  if (!email) throw new Error('Usage: node scripts/admin.mjs invite <email>');

  let user = await findAuthUser(email);
  if (!user) {
    // A long random password nobody ever sees. The account has to have one,
    // but the recovery link is what the person will actually use.
    user = await api('/auth/v1/admin/users', {
      method: 'POST',
      body: {
        email,
        password: generatePassword(32),
        email_confirm: true,
        user_metadata: { full_name: 'Administrator' },
      },
    });
  }

  await setRole(user.id, 'admin');
  await api('/auth/v1/recover', { method: 'POST', body: { email } });

  log(`${email} is an administrator.`);
  log('Sent a set-password email. Nothing was printed here.');
}

async function promote(email) {
  if (!email) throw new Error('Usage: node scripts/admin.mjs promote <email>');

  const user = await findAuthUser(email);
  if (!user) {
    throw new Error(
      `No account for ${email}. They should sign up first, or use ` +
        `"create ${email}".`,
    );
  }

  await setRole(user.id, 'admin');
  const profile = await profileFor(user.id);
  if (profile?.role !== 'admin') {
    throw new Error('The role did not stick. Does a profile row exist?');
  }
  log(`${email} is now an administrator.`);
}

async function revoke(email) {
  if (!email) throw new Error('Usage: node scripts/admin.mjs revoke <email>');

  const user = await findAuthUser(email);
  if (!user) throw new Error(`No account for ${email}.`);

  const admins = await api('/rest/v1/profiles?role=eq.admin&select=id');
  if (admins.length <= 1 && admins.some((a) => a.id === user.id)) {
    // Removing the last admin locks everyone out of the console, and the only
    // way back is this script and a service role key.
    throw new Error(
      'That is the only administrator. Create another one before revoking it.',
    );
  }

  await setRole(user.id, 'user');
  log(`${email} is no longer an administrator.`);
}

/**
 * Deletes the accounts the test suite leaves behind.
 *
 * `cleanup()` runs in an `after` hook, so a suite that fails partway, times out
 * or is interrupted never reaches it and its users stay on the project. They
 * accumulate quietly, and at least one of them holds the admin role, because
 * the RLS tests need an admin to test against. A privileged account nobody is
 * watching is worth sweeping up rather than tolerating.
 *
 * Only the generated pattern is matched, so a real address can never be caught
 * by this even by accident.
 */
const TEST_EMAIL = /^spdtest_[0-9a-f-]{36}@example\.com$/i;

async function prune({ dryRun = false } = {}) {
  const rows = await api('/rest/v1/profiles?select=id,email,role');
  const doomed = rows.filter((r) => TEST_EMAIL.test(r.email ?? ''));

  if (doomed.length === 0) {
    log('No test accounts to remove.');
    return;
  }

  const privileged = doomed.filter((r) => r.role !== 'user');
  log(
    `${doomed.length} test account${doomed.length === 1 ? '' : 's'} found` +
      (privileged.length
        ? `, ${privileged.length} of them privileged`
        : ''),
  );

  if (dryRun) {
    for (const row of doomed) console.log(`  would delete  ${row.email}`);
    return;
  }

  let removed = 0;
  for (const row of doomed) {
    // Deleting the auth user cascades to the profile and everything hanging
    // off it, so there is no orphaned pickup or payment left behind.
    await api(`/auth/v1/admin/users/${row.id}`, { method: 'DELETE' });
    removed++;
  }
  log(`Deleted ${removed} test account${removed === 1 ? '' : 's'}.`);
}

const commands = {
  list,
  create,
  invite,
  promote,
  revoke,
  prune,
  'prune:dry': () => prune({ dryRun: true }),
};
const [command, ...args] = process.argv.slice(2);

if (!command || !commands[command]) {
  console.error(
    `Usage: node scripts/admin.mjs <${Object.keys(commands).join('|')}> [email]`,
  );
  process.exit(1);
}

commands[command](...args).catch((error) => {
  console.error(`[admin] ${error.message}`);
  process.exit(1);
});

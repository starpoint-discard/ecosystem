#!/usr/bin/env node
/**
 * Three confirmed accounts, one per role, for testing against the real project.
 *
 *   node scripts/demo-accounts.mjs create [password]
 *   node scripts/demo-accounts.mjs list
 *   node scripts/demo-accounts.mjs remove
 *
 * Four decisions worth knowing:
 *
 * **The addresses are at `example.com`,** which IANA reserves and nobody can
 * receive mail at. The accounts are confirmed on creation, so no mail is
 * needed, and a reserved domain means a password reset or a pickup receipt can
 * never reach a real person by accident. The cost is that email flows (the
 * six digit code, password recovery) cannot be tested with these accounts.
 * Pass real addresses in `DEMO_EMAIL_*` if that is what you need.
 *
 * **They deliberately do not match the pattern `admin.mjs prune` sweeps.**
 * That one only matches `spdtest_<uuid>@example.com`, which the test suite
 * generates, so these three survive a prune. Removing them is this script's
 * own `remove` command.
 *
 * **The rider is created the way a rider really is:** signed in as themselves
 * calling `register_as_rider`, then approved by the demo administrator calling
 * `review_rider`. Inserting the row with the service role would produce a row
 * no real code path can produce, which is how a test account ends up proving
 * something untrue.
 *
 * **No documents are attached to the rider,** because there are no real ones.
 * That is also the more useful state: it is what the console warns about and
 * what the rider app's "Documents needed" path exists for.
 */
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomBytes } from 'node:crypto';
import process from 'node:process';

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
const ANON_KEY = env.SUPABASE_ANON_KEY ?? env.SUPABASE_PUBLISHABLE_KEY;

if (!URL_BASE || !SERVICE_KEY || !ANON_KEY) {
  console.error(
    'Missing SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY or SUPABASE_ANON_KEY in ' +
      '.env. See .env.example.',
  );
  process.exit(1);
}

/** Where the demo rider is placed, so the jobs feed has somewhere to search. */
const DANSOMAN = { lat: 5.54, lng: -0.28 };

const ACCOUNTS = [
  {
    key: 'customer',
    email: env.DEMO_EMAIL_CUSTOMER ?? 'demo.customer@example.com',
    fullName: 'Akosua Darko',
    phone: '+233200000101',
    role: 'user',
  },
  {
    key: 'rider',
    email: env.DEMO_EMAIL_RIDER ?? 'demo.rider@example.com',
    fullName: 'Kwame Asante',
    phone: '+233200000102',
    role: 'rider',
  },
  {
    key: 'admin',
    email: env.DEMO_EMAIL_ADMIN ?? 'demo.admin@example.com',
    fullName: 'Starpoint Operations',
    phone: '+233200000103',
    role: 'admin',
  },
];

const log = (...a) => console.log('[demo]', ...a);

async function call(path, { method = 'GET', body, token, headers = {} } = {}) {
  const res = await fetch(`${URL_BASE}${path}`, {
    method,
    headers: {
      apikey: token ? ANON_KEY : SERVICE_KEY,
      Authorization: `Bearer ${token ?? SERVICE_KEY}`,
      'Content-Type': 'application/json',
      ...headers,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(30_000),
  });
  const text = await res.text();
  let data = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = text;
    }
  }
  if (!res.ok) {
    throw new Error(
      `${method} ${path} failed (${res.status}): ${JSON.stringify(data)}`,
    );
  }
  return data;
}

/**
 * A password that satisfies the project's policy by construction.
 *
 * The policy is eight characters with a lower case letter, an upper case
 * letter and a digit. Generating at random and hoping is almost always fine
 * and occasionally produces an account nobody can sign into, so one of each is
 * placed deliberately and the rest is random.
 */
function generatePassword() {
  const lower = 'abcdefghijkmnopqrstuvwxyz';
  const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  const digits = '23456789';
  // Ambiguous glyphs are left out above, because this gets read off a screen
  // and typed by hand, and confusing O with 0 at that point wastes an evening.
  const rest = `${lower}${upper}${digits}!@#%^*-_=+`;
  const pick = (set) => set[randomBytes(1)[0] % set.length];

  const middle = Array.from({ length: 17 }, () => pick(rest)).join('');
  return `${pick(upper)}${middle}${pick(lower)}${pick(digits)}`;
}

async function findAuthUser(email) {
  const data = await call(
    `/auth/v1/admin/users?filter=${encodeURIComponent(email)}`,
  );
  // The filter is fuzzy, so an exact comparison still has to happen here.
  return (
    (data.users ?? []).find(
      (u) => (u.email ?? '').toLowerCase() === email.toLowerCase(),
    ) ?? null
  );
}

async function signIn(email, password) {
  const data = await call('/auth/v1/token?grant_type=password', {
    method: 'POST',
    body: { email, password },
  });
  return data.access_token;
}

/** Creates the account, or resets an existing one to a known password. */
async function ensureAccount(account, password) {
  const existing = await findAuthUser(account.email);

  if (existing) {
    await call(`/auth/v1/admin/users/${existing.id}`, {
      method: 'PUT',
      body: {
        password,
        email_confirm: true,
        user_metadata: { full_name: account.fullName, phone: account.phone },
      },
    });
    log(`${account.email} already existed, password reset`);
    return existing.id;
  }

  const user = await call('/auth/v1/admin/users', {
    method: 'POST',
    body: {
      email: account.email,
      password,
      // Confirmed on creation. These addresses can never receive mail, so
      // waiting for a confirmation link would mean an account nobody can use.
      email_confirm: true,
      user_metadata: { full_name: account.fullName, phone: account.phone },
    },
  });
  log(`created ${account.email}`);
  return user.id;
}

/**
 * Sets the role.
 *
 * The sign up trigger writes `role = 'user'` unconditionally and ignores
 * client supplied metadata, which is what stops a stranger granting themselves
 * the console during sign up. So elevating needs the service role, exactly as
 * `admin.mjs` documents.
 */
async function setRole(id, role) {
  if (role === 'user') return;
  await call(`/rest/v1/profiles?id=eq.${id}`, {
    method: 'PATCH',
    body: { role },
    headers: { Prefer: 'return=minimal' },
  });
}

async function create(suppliedPassword) {
  const password = suppliedPassword ?? generatePassword();
  const ids = {};

  for (const account of ACCOUNTS) {
    ids[account.key] = await ensureAccount(account, password);
    await setRole(ids[account.key], account.role);
  }

  const riderAccount = ACCOUNTS.find((a) => a.key === 'rider');
  const adminAccount = ACCOUNTS.find((a) => a.key === 'admin');

  // Through the real functions, as a real rider and a real administrator, so
  // the row is one the app could actually have produced.
  const riderToken = await signIn(riderAccount.email, password);
  await call('/rest/v1/rpc/register_as_rider', {
    method: 'POST',
    token: riderToken,
    body: { p_vehicle_type: 'tricycle', p_vehicle_registration: 'GT 1234-24', p_licence_number: 'DL-DEMO-01' },
  });

  const adminToken = await signIn(adminAccount.email, password);
  await call('/rest/v1/rpc/review_rider', {
    method: 'POST',
    token: adminToken,
    body: { p_rider_id: ids.rider, p_approve: true },
  });

  // Online with a position, so the jobs feed has something to search from.
  // Without both, `nearby_pickups` correctly returns nothing and the feed
  // looks broken rather than empty.
  await call(`/rest/v1/rider_profiles?id=eq.${ids.rider}`, {
    method: 'PATCH',
    token: riderToken,
    body: { is_online: true },
    headers: { Prefer: 'return=minimal' },
  });
  await call('/rest/v1/rpc/push_rider_position', {
    method: 'POST',
    token: riderToken,
    body: { p_lat: DANSOMAN.lat, p_lng: DANSOMAN.lng },
  });

  console.log('');
  console.log('  Password for all three    ' + password);
  console.log('');
  for (const account of ACCOUNTS) {
    console.log(
      `  ${account.role.padEnd(6)}  ${account.email.padEnd(30)}  ${account.fullName}`,
    );
  }
  console.log('');
  console.log('  The rider is approved, online and placed in Dansoman, with no');
  console.log('  documents uploaded, which is what the console warns about.');
  console.log('  These three survive "npm run admin:prune". Remove them with');
  console.log('  "node scripts/demo-accounts.mjs remove".');
  console.log('');
  console.log('  This password is in your terminal history. Treat these as');
  console.log('  real accounts on the live project, because they are.');
}

async function list() {
  for (const account of ACCOUNTS) {
    const rows = await call(
      `/rest/v1/profiles?email=eq.${encodeURIComponent(account.email)}` +
        '&select=email,full_name,role,is_active',
    );
    if (rows.length === 0) {
      console.log(`  missing   ${account.email}`);
      continue;
    }
    const row = rows[0];
    const state = row.is_active ? '' : '  [DEACTIVATED]';
    console.log(
      `  ${row.role.padEnd(6)}  ${row.email.padEnd(30)}  ${row.full_name}${state}`,
    );
  }
}

async function remove() {
  let removed = 0;
  for (const account of ACCOUNTS) {
    const user = await findAuthUser(account.email);
    if (!user) continue;
    // Deleting the auth user cascades to the profile and everything hanging
    // off it, so no orphaned pickup or payment is left behind.
    await call(`/auth/v1/admin/users/${user.id}`, { method: 'DELETE' });
    log(`deleted ${account.email}`);
    removed++;
  }
  log(removed === 0 ? 'nothing to remove.' : `removed ${removed}.`);
}

const commands = { create, list, remove };
const [command, ...args] = process.argv.slice(2);

if (!command || !commands[command]) {
  console.error(
    `Usage: node scripts/demo-accounts.mjs <${Object.keys(commands).join('|')}>`,
  );
  process.exit(1);
}

commands[command](...args).catch((error) => {
  console.error(`[demo] ${error.message}`);
  process.exit(1);
});

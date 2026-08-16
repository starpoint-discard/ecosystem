/**
 * Test harness that talks to the real project over HTTP as real users.
 *
 * Row level security only means something when it is exercised the way a client
 * exercises it: a genuine JWT against PostgREST. Testing policies through the
 * service role would bypass the very thing under test, so every assertion here
 * runs as an ordinary signed in user.
 */
import { readFileSync, existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomUUID } from 'node:crypto';

const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');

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

export const env = loadEnv();
export const SUPABASE_URL = env.SUPABASE_URL;
export const SERVICE_KEY = env.SUPABASE_SERVICE_ROLE_KEY;
export const ANON_KEY = env.SUPABASE_ANON_KEY;

if (!SUPABASE_URL || !SERVICE_KEY || !ANON_KEY) {
  throw new Error('SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY and SUPABASE_ANON_KEY must be set.');
}

/** A signed in (or anonymous) client scoped to one identity. */
export class Client {
  constructor(token = ANON_KEY, { label = 'anon' } = {}) {
    this.token = token;
    this.label = label;
  }

  async request(path, { method = 'GET', body, headers = {}, prefer } = {}) {
    const res = await fetch(`${SUPABASE_URL}${path}`, {
      method,
      headers: {
        apikey: ANON_KEY,
        Authorization: `Bearer ${this.token}`,
        'Content-Type': 'application/json',
        ...(prefer ? { Prefer: prefer } : {}),
        ...headers,
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(60_000),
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
    return { status: res.status, ok: res.ok, data };
  }

  /** PostgREST select. `query` is a raw query string, for example 'id=eq.123'. */
  select(table, query = '') {
    return this.request(`/rest/v1/${table}${query ? `?${query}` : ''}`);
  }

  insert(table, rows) {
    return this.request(`/rest/v1/${table}`, {
      method: 'POST',
      body: rows,
      prefer: 'return=representation',
    });
  }

  update(table, query, patch) {
    return this.request(`/rest/v1/${table}?${query}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=representation',
    });
  }

  delete(table, query) {
    return this.request(`/rest/v1/${table}?${query}`, { method: 'DELETE' });
  }

  /** Calls a Postgres function through PostgREST. */
  rpc(fn, args = {}) {
    return this.request(`/rest/v1/rpc/${fn}`, { method: 'POST', body: args });
  }
}

export const serviceClient = new Client(SERVICE_KEY, { label: 'service_role' });

/**
 * Creates a confirmed auth user and returns a client signed in as them.
 * Email confirmation is skipped so tests do not depend on a mailbox.
 */
export async function createUser({ role = 'user', fullName = 'Test User', phone = null } = {}) {
  const email = `spdtest_${randomUUID()}@example.com`;
  const password = `Test-${randomUUID().slice(0, 12)}!aA1`;

  const created = await serviceClient.request('/auth/v1/admin/users', {
    method: 'POST',
    body: {
      email,
      password,
      email_confirm: true,
      user_metadata: { full_name: fullName, ...(phone ? { phone } : {}) },
    },
  });
  if (!created.ok) {
    throw new Error(`Could not create user: ${JSON.stringify(created.data)}`);
  }
  const id = created.data.id;

  // The handle_new_user trigger always writes role 'user'. Elevating here uses
  // the service role deliberately, standing in for an admin action, so the
  // tests can then verify a client cannot do the same thing for itself.
  if (role !== 'user') {
    const patched = await serviceClient.update('profiles', `id=eq.${id}`, { role });
    if (!patched.ok) throw new Error(`Could not set role: ${JSON.stringify(patched.data)}`);
  }

  const signIn = await new Client(ANON_KEY).request('/auth/v1/token?grant_type=password', {
    method: 'POST',
    body: { email, password },
  });
  if (!signIn.ok) throw new Error(`Could not sign in: ${JSON.stringify(signIn.data)}`);

  const client = new Client(signIn.data.access_token, { label: `${role}:${email}` });
  client.id = id;
  client.email = email;
  client.password = password;
  return client;
}

/** Promotes a rider to approved, as an admin would through review_rider. */
export async function approveRider(riderId) {
  const existing = await serviceClient.select('rider_profiles', `id=eq.${riderId}`);
  if (!existing.data?.length) {
    await serviceClient.insert('rider_profiles', { id: riderId, vehicle_type: 'tricycle' });
  }
  const res = await serviceClient.update('rider_profiles', `id=eq.${riderId}`, {
    status: 'approved',
  });
  if (!res.ok) throw new Error(`Could not approve rider: ${JSON.stringify(res.data)}`);
  return res.data[0];
}

/** Puts an approved rider online at a position, which the matcher requires. */
export async function placeRider(riderId, lat, lng) {
  await serviceClient.update('rider_profiles', `id=eq.${riderId}`, { is_online: true });
  const res = await serviceClient.insert('rider_locations', {
    rider_id: riderId,
    location: `SRID=4326;POINT(${lng} ${lat})`,
  });
  if (!res.ok) throw new Error(`Could not place rider: ${JSON.stringify(res.data)}`);
}

export async function createAddress(client, { lat = 5.556, lng = -0.1969, isDefault = true } = {}) {
  const res = await client.insert('addresses', {
    user_id: client.id,
    label: 'Home',
    digital_address: 'GA-183-9425',
    street: 'Loso Park',
    locality: 'Dansoman',
    region: 'Greater Accra',
    location: `SRID=4326;POINT(${lng} ${lat})`,
    is_default: isDefault,
  });
  if (!res.ok) throw new Error(`Could not create address: ${JSON.stringify(res.data)}`);
  return res.data[0];
}

export async function catalogIds() {
  const [wasteTypes, binSizes, addons] = await Promise.all([
    serviceClient.select('waste_types', 'slug=eq.household&select=id,base_price'),
    serviceClient.select('bin_sizes', 'slug=eq.medium&select=id,price_multiplier'),
    serviceClient.select('service_addons', 'slug=eq.pick_and_wash&select=id,price'),
  ]);
  return {
    wasteType: wasteTypes.data[0],
    binSize: binSizes.data[0],
    addon: addons.data[0],
  };
}

/** Removes every user this suite created, and their rows by cascade. */
export async function cleanup(clients) {
  for (const client of clients.filter(Boolean)) {
    if (!client.id) continue;
    await serviceClient.request(`/auth/v1/admin/users/${client.id}`, { method: 'DELETE' });
  }
}

/** True when PostgREST refused the write, whether by policy or by a guard trigger. */
export function isDenied({ status, data }) {
  if (status === 401 || status === 403) return true;
  const code = data?.code;
  return code === '42501' || code === 'PGRST301' || code === '42P01';
}

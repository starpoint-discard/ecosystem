#!/usr/bin/env node
/**
 * Deploys Edge Functions through the Supabase Management API.
 *
 * There is no Supabase CLI on this machine and the repo has never had one, so
 * migrations already go up through the Management API in `migrate.mjs`. Edge
 * Functions go the same way for the same reason: a deployment step that only
 * works on somebody else's laptop is not a deployment step.
 *
 *   node scripts/functions.mjs list
 *   node scripts/functions.mjs deploy payments
 *   node scripts/functions.mjs secrets
 *
 * `deploy` uploads the folder under `supabase/functions/<slug>`, with JWT
 * verification off: the payment webhook is called by a provider that has no
 * Supabase token, and the function checks the request signature itself. Any
 * route in a function deployed this way must therefore do its own auth, which
 * `payments/initialize` does by reading as the caller's token.
 */
import { readFile, readdir } from 'node:fs/promises';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import process from 'node:process';

// Resolved the way `migrate.mjs` does it. A URL pathname is percent encoded
// and carries a leading slash on Windows, which turns into `C:\C:\...`.
const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const FUNCTIONS_DIR = join(ROOT, 'supabase', 'functions');
const API = 'https://api.supabase.com/v1';

/** Reads the repo root `.env` the same way the other scripts do. */
async function loadEnv() {
  const text = await readFile(resolve(ROOT, '..', '.env'), 'utf8');
  const env = {};
  for (const line of text.split(/\r?\n/)) {
    const match = /^\s*([A-Z0-9_]+)\s*=\s*(.*)$/.exec(line);
    if (match) env[match[1]] = match[2].trim().replace(/^["']|["']$/g, '');
  }
  return env;
}

const env = await loadEnv();
const TOKEN = env.SUPABASE_ACCESS_TOKEN;
const REF = env.SUPABASE_PROJECT_REF;

if (!TOKEN || !REF) {
  console.error(
    'SUPABASE_ACCESS_TOKEN and SUPABASE_PROJECT_REF must be set in .env.',
  );
  process.exit(1);
}

async function api(path, { method = 'GET', body, headers = {} } = {}) {
  const res = await fetch(`${API}/projects/${REF}${path}`, {
    method,
    headers: { Authorization: `Bearer ${TOKEN}`, ...headers },
    body,
  });
  const text = await res.text();
  let data = text;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    // Left as text, which is what an error page is.
  }
  if (!res.ok) {
    throw new Error(`${method} ${path} returned ${res.status}: ${text}`);
  }
  return data;
}

/** Every file in the function folder, so a function can span files. */
async function collect(dir, base = dir) {
  const out = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...(await collect(full, base)));
    else out.push({ path: relative(base, full).replaceAll('\\', '/'), full });
  }
  return out;
}

async function deploy(slug) {
  const files = await collect(join(FUNCTIONS_DIR, slug));
  if (!files.some((f) => f.path === 'index.ts')) {
    throw new Error(`${slug} has no index.ts to start from.`);
  }

  const form = new FormData();
  form.append(
    'metadata',
    new Blob(
      [
        JSON.stringify({
          name: slug,
          entrypoint_path: 'index.ts',
          // The provider calling the webhook holds no Supabase token. The
          // function authenticates every route itself instead.
          verify_jwt: false,
        }),
      ],
      { type: 'application/json' },
    ),
  );

  for (const file of files) {
    form.append(
      'file',
      new Blob([await readFile(file.full)], { type: 'text/plain' }),
      file.path,
    );
    console.log(`  + ${file.path}`);
  }

  const result = await api(`/functions/deploy?slug=${slug}`, {
    method: 'POST',
    body: form,
  });
  console.log(
    `deployed ${slug} version ${result.version} (${result.status}) at ` +
      `${env.SUPABASE_URL}/functions/v1/${slug}`,
  );
}

/**
 * Pushes the provider configuration the function reads.
 *
 * Empty values are skipped rather than written as empty secrets, because an
 * empty `PAYSTACK_SECRET_KEY` on the project would be indistinguishable from
 * a configured one that happens to be blank, and the signature check treats
 * an absent secret as refuse everything.
 */
async function secrets() {
  const wanted = ['PAYMENT_PROVIDER', 'PAYSTACK_SECRET_KEY', 'PAYSTACK_PUBLIC_KEY'];
  const payload = wanted
    .filter((name) => (env[name] ?? '') !== '')
    .map((name) => ({ name, value: env[name] }));

  const missing = wanted.filter((name) => (env[name] ?? '') === '');
  if (missing.length > 0) {
    console.log(`not set in .env, so not pushed: ${missing.join(', ')}`);
  }
  if (payload.length === 0) {
    console.log('nothing to push.');
    return;
  }

  await api('/secrets', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  console.log(`pushed ${payload.map((s) => s.name).join(', ')}`);
}

const [command, argument] = process.argv.slice(2);

switch (command) {
  case 'list': {
    const list = await api('/functions');
    if (list.length === 0) console.log('no functions deployed.');
    for (const fn of list) {
      console.log(
        `${fn.slug}  version ${fn.version}  ${fn.status}  ` +
          `verify_jwt=${fn.verify_jwt}`,
      );
    }
    break;
  }
  case 'deploy':
    if (!argument) {
      console.error('Which function? For example: deploy payments');
      process.exit(1);
    }
    await deploy(argument);
    break;
  case 'secrets':
    await secrets();
    break;
  default:
    console.error('Usage: functions.mjs list | deploy <slug> | secrets');
    process.exit(1);
}

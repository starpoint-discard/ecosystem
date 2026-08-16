#!/usr/bin/env node
/**
 * Migration runner built on the Supabase Management API.
 *
 * The Supabase CLI is the usual tool, but it is not installed here and it wants
 * Docker for local work. The Management API can execute SQL against the project
 * directly, which is enough to apply, track and verify migrations from any
 * machine with a token. Applied migrations are recorded in a table so a rerun is
 * a no-op rather than a duplicate apply.
 */
import { readFile, readdir } from 'node:fs/promises';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';

const BACKEND_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const REPO_ROOT = resolve(BACKEND_ROOT, '..');
const MIGRATIONS_DIR = resolve(BACKEND_ROOT, 'supabase/migrations');
const SEED_FILE = resolve(BACKEND_ROOT, 'supabase/seed.sql');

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
const PROJECT_REF = env.SUPABASE_PROJECT_REF;
const TOKEN = env.SUPABASE_ACCESS_TOKEN;

if (!PROJECT_REF || !TOKEN) {
  console.error('Missing SUPABASE_PROJECT_REF or SUPABASE_ACCESS_TOKEN. See .env.example.');
  process.exit(1);
}

const log = (...a) => console.log('[migrate]', ...a);

/** Executes SQL against the project. Returns the result rows. */
async function query(sql) {
  const res = await fetch(
    `https://api.supabase.com/v1/projects/${PROJECT_REF}/database/query`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${TOKEN}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ query: sql }),
      signal: AbortSignal.timeout(180_000),
    },
  );

  const text = await res.text();
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    body = text;
  }

  if (!res.ok) {
    const message = typeof body === 'string' ? body : (body.message ?? JSON.stringify(body));
    throw new Error(`SQL failed (${res.status}): ${message}`);
  }
  return body;
}

// The ledger sits in public so PostgREST can see it, which means it needs
// locking down explicitly. RLS on with no policies denies every client role;
// only service_role, which bypasses RLS, can read or write it.
const LEDGER = `
create table if not exists public.schema_migrations (
  version     text primary key,
  checksum    text not null,
  applied_at  timestamptz not null default now()
);
alter table public.schema_migrations enable row level security;
revoke all on public.schema_migrations from anon, authenticated;
`;

async function appliedMigrations() {
  await query(LEDGER);
  const rows = await query('select version, checksum from public.schema_migrations;');
  return new Map((rows ?? []).map((r) => [r.version, r.checksum]));
}

const checksum = (sql) => createHash('sha256').update(sql).digest('hex').slice(0, 16);

async function migrationFiles() {
  const files = (await readdir(MIGRATIONS_DIR)).filter((f) => f.endsWith('.sql')).sort();
  return Promise.all(
    files.map(async (file) => {
      const sql = await readFile(resolve(MIGRATIONS_DIR, file), 'utf8');
      return { version: basename(file, '.sql'), file, sql, checksum: checksum(sql) };
    }),
  );
}

async function up() {
  const applied = await appliedMigrations();
  const migrations = await migrationFiles();
  let ran = 0;

  for (const migration of migrations) {
    const previous = applied.get(migration.version);
    if (previous) {
      // A changed checksum means someone edited an applied migration. That
      // silently diverges environments, so refuse rather than guess.
      if (previous !== migration.checksum) {
        throw new Error(
          `${migration.version} was already applied but its contents changed. ` +
            'Add a new migration instead of editing an applied one.',
        );
      }
      continue;
    }

    log(`applying ${migration.file}`);
    // Each migration runs as one statement batch so a failure part way through
    // rolls back rather than leaving the schema half migrated.
    await query(`begin;\n${migration.sql}\ncommit;`);
    await query(
      `insert into public.schema_migrations (version, checksum)
       values ('${migration.version}', '${migration.checksum}');`,
    );
    ran++;
  }

  log(ran === 0 ? 'already up to date' : `applied ${ran} migration(s)`);
}

async function status() {
  const applied = await appliedMigrations();
  const migrations = await migrationFiles();
  for (const m of migrations) {
    const state = !applied.has(m.version)
      ? 'PENDING'
      : applied.get(m.version) === m.checksum
        ? 'applied'
        : 'CHANGED';
    console.log(`  ${state.padEnd(8)} ${m.file}`);
  }
  const pending = migrations.filter((m) => !applied.has(m.version)).length;
  log(`${migrations.length} migration(s), ${pending} pending`);
}

async function seed() {
  if (!existsSync(SEED_FILE)) {
    log('no seed.sql, nothing to do');
    return;
  }
  log('seeding reference data');
  await query(await readFile(SEED_FILE, 'utf8'));
  log('seeded');
}

/**
 * Drops the public schema and reapplies everything. Destructive by design and
 * refuses to run unless explicitly confirmed, because the configured project is
 * the live one.
 */
async function reset() {
  if (!process.argv.includes('--yes')) {
    console.error(
      `Refusing to reset project ${PROJECT_REF} without --yes. ` +
        'This drops the entire public schema and all data in it.',
    );
    process.exit(1);
  }
  log(`resetting public schema on ${PROJECT_REF}`);
  await query('drop schema if exists public cascade; create schema public;');
  await query('grant usage on schema public to anon, authenticated, service_role;');
  await up();
  await seed();
}

const commands = { up, status, seed, reset };
const command = process.argv[2] ?? 'up';

if (!commands[command]) {
  console.error(`Unknown command "${command}". Use: ${Object.keys(commands).join(', ')}`);
  process.exit(1);
}

commands[command]().catch((err) => {
  console.error(`[migrate] ${err.message}`);
  process.exit(1);
});

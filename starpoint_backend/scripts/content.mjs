#!/usr/bin/env node
/**
 * Content pages: one source, two destinations.
 *
 *   node scripts/content.mjs build      regenerate the migration from pages.json
 *   node scripts/content.mjs publish    upsert pages.json straight into the live DB
 *
 * The copy for About, Learn More, Legal, Privacy and the Rider Guide lives in
 * `supabase/content/pages.json`, so there is exactly one place to edit it. From
 * there it fans out two ways, which is the whole point of this script:
 *
 *   `build` writes it into a migration, so a fresh database gets the right copy.
 *   `publish` writes it to the running database over PostgREST, so a correction
 *   lands without waiting for a migration. The Management API's SQL endpoint is
 *   intermittent on this project, and publish does not depend on it: it talks to
 *   the same data plane the apps do, as the service role.
 *
 * Bodies are stored as plain strings in the small markup SpdRichDocument
 * renders. The database bumps `version` on a body change by trigger, which is
 * how the apps know to show a changed legal page again.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import process from 'node:process';

const BACKEND_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const REPO_ROOT = resolve(BACKEND_ROOT, '..');
const PAGES_JSON = resolve(BACKEND_ROOT, 'supabase', 'content', 'pages.json');
const MIGRATION = resolve(
  BACKEND_ROOT,
  'supabase',
  'migrations',
  '0025_content_pages.sql',
);

function loadEnv() {
  const out = {};
  const file = resolve(REPO_ROOT, '.env');
  for (const raw of readFileSync(file, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq > 0) out[line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
  }
  return { ...out, ...process.env };
}

const pages = JSON.parse(readFileSync(PAGES_JSON, 'utf8'));
const log = (...a) => console.log('[content]', ...a);

/** Doubles single quotes for a SQL string literal. */
const sql = (text) => text.replaceAll("'", "''");

function build() {
  const header = [
    '-- Content for the About, Learn More, Legal, Privacy and Rider Guide pages.',
    '--',
    '-- GENERATED from supabase/content/pages.json by scripts/content.mjs build.',
    '-- Edit the JSON, not this file. The copy lives in the database on purpose,',
    '-- so it can be corrected without a release; the version bump by trigger is',
    '-- what lets the apps notice a change.',
    '',
    'insert into public.content_pages (slug, title, body, audience)',
    'values',
  ];
  const rows = pages.map(
    (p) =>
      `  ('${sql(p.slug)}', '${sql(p.title)}',\n   '${sql(p.body)}',\n   '${sql(p.audience)}')`,
  );
  const tail = [
    'on conflict (slug) do update',
    '  set title = excluded.title,',
    '      body = excluded.body,',
    '      audience = excluded.audience,',
    '      is_published = true,',
    '      version = public.content_pages.version + 1;',
    '',
  ];
  const out = [...header, rows.join(',\n'), ...tail].join('\n');
  writeFileSync(MIGRATION, out, 'utf8');
  log(`wrote ${MIGRATION}`);
}

async function publish() {
  const env = loadEnv();
  const base = env.SUPABASE_URL;
  const key = env.SUPABASE_SERVICE_ROLE_KEY;
  if (!base || !key) {
    console.error('SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set.');
    process.exit(1);
  }

  for (const page of pages) {
    // Patch by slug. Every page already exists from the seed, and patching the
    // body fires the version-bump trigger, so a real change is seen as one.
    const res = await fetch(
      `${base}/rest/v1/content_pages?slug=eq.${encodeURIComponent(page.slug)}`,
      {
        method: 'PATCH',
        headers: {
          apikey: key,
          Authorization: `Bearer ${key}`,
          'Content-Type': 'application/json',
          Prefer: 'return=representation',
        },
        body: JSON.stringify({
          title: page.title,
          body: page.body,
          audience: page.audience,
          is_published: true,
        }),
        signal: AbortSignal.timeout(60_000),
      },
    );
    const text = await res.text();
    if (!res.ok) {
      throw new Error(`${page.slug} failed (${res.status}): ${text}`);
    }
    const rows = JSON.parse(text);
    if (rows.length === 0) {
      // No such row yet: insert it, so a brand new slug still publishes.
      const ins = await fetch(`${base}/rest/v1/content_pages`, {
        method: 'POST',
        headers: {
          apikey: key,
          Authorization: `Bearer ${key}`,
          'Content-Type': 'application/json',
          Prefer: 'return=representation',
        },
        body: JSON.stringify({
          slug: page.slug,
          title: page.title,
          body: page.body,
          audience: page.audience,
          is_published: true,
        }),
        signal: AbortSignal.timeout(60_000),
      });
      if (!ins.ok) {
        throw new Error(`${page.slug} insert failed (${ins.status})`);
      }
      log(`inserted ${page.slug}`);
    } else {
      log(`published ${page.slug} (version ${rows[0].version})`);
    }
  }
  log(`done, ${pages.length} pages.`);
}

const command = process.argv[2];
if (command === 'build') {
  build();
} else if (command === 'publish') {
  await publish();
} else {
  console.error('Usage: content.mjs build | publish');
  process.exit(1);
}

#!/usr/bin/env node
/**
 * Keeps lib/core byte identical across the two Flutter apps.
 *
 * Each app folder is deliberately self contained: it carries its own copy of the
 * design system, the Supabase wiring and the geo stack, so a directory can be
 * copied out on its own and still build, test and release. That is worth keeping,
 * but it means every core change has to land twice, and until now that was held
 * together by discipline alone. Every cross-app fix in the history is a mirrored
 * double edit, which is exactly the shape of change that eventually gets made once
 * and forgotten the second time.
 *
 * So core is authored once in the canonical app and copied, and CI asserts the two
 * trees match. The duplication stays; the drift cannot.
 *
 *   node tools/sync-core.mjs           copy canonical over the other app
 *   node tools/sync-core.mjs --check   verify they match, non-zero if they do not
 *
 * Nothing here is app specific by design. If a file ever genuinely needs to differ
 * between the two apps, it does not belong in lib/core.
 */
import { readdir, readFile, writeFile, mkdir, stat } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { resolve, relative, dirname, join, sep } from 'node:path';

const REPO_ROOT = resolve(import.meta.dirname, '..');
const CANONICAL = 'starpoint_discard_userapp';
const MIRRORS = ['starpoint_discard_riderapp'];
const CORE = join('lib', 'core');

const corePath = (app) => resolve(REPO_ROOT, app, CORE);
const log = (...a) => console.log('[sync-core]', ...a);

/** Every file under dir, as paths relative to it, sorted so two walks compare directly. */
async function walk(dir, base = dir, out = []) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) await walk(full, base, out);
    else if (entry.isFile()) out.push(relative(base, full).split(sep).join('/'));
  }
  return out.sort();
}

async function readIfPresent(path) {
  try {
    return await readFile(path);
  } catch {
    return null;
  }
}

async function compare(app) {
  const from = corePath(CANONICAL);
  const to = corePath(app);
  if (!existsSync(to)) throw new Error(`${app} has no ${CORE}`);

  const theirs = new Set(await walk(to));
  const differences = [];

  for (const rel of await walk(from)) {
    theirs.delete(rel);
    const a = await readFile(resolve(from, rel));
    const b = await readIfPresent(resolve(to, rel));
    if (b === null) differences.push({ rel, kind: 'missing' });
    else if (!a.equals(b)) differences.push({ rel, kind: 'differs' });
  }
  // Anything left is in the mirror but not in the canonical tree.
  for (const rel of theirs) differences.push({ rel, kind: 'extra' });

  return differences;
}

async function copyTo(app, differences) {
  const from = corePath(CANONICAL);
  const to = corePath(app);
  for (const { rel, kind } of differences) {
    if (kind === 'extra') {
      log(`  ${app}: ${rel} exists only in the mirror; remove it by hand if it is dead`);
      continue;
    }
    const target = resolve(to, rel);
    await mkdir(dirname(target), { recursive: true });
    await writeFile(target, await readFile(resolve(from, rel)));
    log(`  ${app}: wrote ${rel} (${kind})`);
  }
}

const check = process.argv.includes('--check');

async function main() {
  if (!existsSync(corePath(CANONICAL))) {
    throw new Error(`canonical ${CANONICAL}/${CORE} not found`);
  }
  const canonicalCount = (await walk(corePath(CANONICAL))).length;
  let total = 0;

  for (const app of MIRRORS) {
    const differences = await compare(app);
    total += differences.length;
    if (!differences.length) {
      log(`${app}: matches (${canonicalCount} files)`);
      continue;
    }
    if (check) {
      log(`${app}: ${differences.length} file(s) out of sync`);
      for (const { rel, kind } of differences) log(`  ${kind.padEnd(7)} ${rel}`);
      continue;
    }
    await copyTo(app, differences);
  }

  if (check && total) {
    console.error(
      `[sync-core] FAILED: lib/core differs across apps. ` +
        `Author the change in ${CANONICAL} and run "node tools/sync-core.mjs".`,
    );
    process.exit(1);
  }
  if (!check && total) log('done');
}

main().catch((err) => {
  console.error('[sync-core] failed:', err.message);
  process.exit(1);
});

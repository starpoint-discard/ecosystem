import { readFileSync, existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
export const DESIGN_DIR = resolve(REPO_ROOT, 'design');
export const CACHE_DIR = resolve(DESIGN_DIR, '.cache');

/**
 * Minimal .env reader. Keeps this tool dependency-free.
 * Real process env wins so CI can override without a file.
 */
export function loadEnv(file = resolve(REPO_ROOT, '.env')) {
  const out = {};
  if (existsSync(file)) {
    for (const raw of readFileSync(file, 'utf8').split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#')) continue;
      const eq = line.indexOf('=');
      if (eq === -1) continue;
      const key = line.slice(0, eq).trim();
      let value = line.slice(eq + 1).trim();
      if (
        (value.startsWith('"') && value.endsWith('"')) ||
        (value.startsWith("'") && value.endsWith("'"))
      ) {
        value = value.slice(1, -1);
      }
      out[key] = value;
    }
  }
  return { ...out, ...process.env };
}

export function requireEnv(env, key) {
  const value = env[key];
  if (!value) {
    throw new Error(
      `Missing ${key}. Copy .env.example to .env at the repo root and fill it in.`,
    );
  }
  return value;
}

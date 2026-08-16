import { copyFile, mkdir, readdir, unlink } from 'node:fs/promises';
import { existsSync, statSync } from 'node:fs';
import { resolve } from 'node:path';
import { walk } from './figma.mjs';
import { slugify } from './screens.mjs';

/**
 * Copies the image fills the apps actually use out of the content addressed dump
 * and into the shared package under readable names.
 *
 * `design/assets/images/` is keyed by Figma's image hash, which is correct for a
 * cache but unusable in code: nobody can tell what
 * `47ea5ccc6616154020c003fd855aa34a006c63e9.png` is. The layer names in the file
 * already say what each image is, so those become the asset names.
 *
 * Only images referenced by a node whose name survives the filter are copied, so
 * the app bundle carries the artwork it needs rather than all 29 MB of the dump.
 */

/** Layer names that carry no meaning and should not become asset names. */
const GENERIC = /^(rectangle|ellipse|image|frame|group|mask group|vector)[\s_\d()]*$/i;

/**
 * Trims Figma's habit of suffixing duplicated layers, so "spd logo 2 FIN 1" and
 * "spd logo 2 FIN 2" collapse onto one asset rather than two identical files.
 */
function assetName(layerName) {
  return slugify(
    layerName
      .replace(/\s*\(\d+\)\s*/g, ' ')
      .replace(/\s+\d+$/, '')
      .trim(),
  );
}

/**
 * Curated names for the artwork the apps ship.
 *
 * A regex over layer names was tried first and produced 15 MB of assets with
 * names like `firefly_an_african_person_disposing_waste_in_a_garbage_tricy`,
 * plus the same picture twice under two hashes. Naming the handful of images
 * that actually appear on a screen is both smaller and readable, and anything
 * missing shows up as a build error rather than a silent blank.
 *
 * Keys are matched against the trimmed Figma layer name.
 */
export const ASSET_ALIASES = new Map([
  ['spd logo fin', 'logo'],
  ['spd logo 2 fin', 'logo_wordmark'],
  ['spd logo pattern', 'logo_pattern'],
  ['tricycle', 'auth_hero'],
  ['firefly an african person disposing waste in a garbage tricycle truck', 'home_hero'],
  ['icons8 google 480px', 'icon_google'],
  ['icons8 garbage truck 128px', 'icon_truck'],
  ['creativedesign logo circle', 'creative_design_logo'],
]);

/**
 * Figma layer names mix separators and carry duplication suffixes: the same
 * artwork appears as "icons8_google_480px_1 1" and "spd logo 2 FIN 2". Folding
 * separators together and dropping the trailing counters is what lets one alias
 * match every copy of an image.
 */
const normaliseLayer = (name) =>
  name
    .toLowerCase()
    .replace(/\s*\(\d+\)\s*/g, ' ')
    .replace(/[_-]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/(\s+\d+)+$/, '')
    .trim();

/**
 * Resolves each curated alias to the image hash behind it. Where a layer appears
 * more than once, the largest file wins, since Figma keeps low resolution copies
 * of the same artwork alongside the full one.
 */
export function buildAssetMap(file, { aliases = ASSET_ALIASES, sizeOf } = {}) {
  const candidates = new Map();

  walk(file.document, (node) => {
    for (const paint of node.fills ?? []) {
      if (paint.type !== 'IMAGE' || !paint.imageRef) continue;
      if (GENERIC.test(node.name)) continue;

      const alias = aliases.get(normaliseLayer(node.name));
      if (!alias) continue;

      const list = candidates.get(alias) ?? new Set();
      list.add(paint.imageRef);
      candidates.set(alias, list);
    }
  });

  const out = [];
  for (const [name, refs] of candidates) {
    // Pick one image per alias so the same artwork is never bundled twice.
    const best = [...refs].sort((a, b) => (sizeOf?.(b) ?? 0) - (sizeOf?.(a) ?? 0))[0];
    out.push({ imageRef: best, name, duplicatesDropped: refs.size - 1 });
  }

  for (const alias of new Set(aliases.values())) {
    if (!candidates.has(alias)) out.push({ name: alias, imageRef: null, missing: true });
  }
  return out.sort((a, b) => a.name.localeCompare(b.name));
}

export async function copyNamedAssets(file, { sourceDir, targetDir, aliases }) {
  const sizeOf = (ref) => {
    const path = resolve(sourceDir, `${ref}.png`);
    return existsSync(path) ? statSync(path).size : 0;
  };
  const assets = buildAssetMap(file, { aliases, sizeOf });
  await mkdir(targetDir, { recursive: true });

  // Clear stale files so a renamed layer does not leave an orphan behind.
  for (const existing of existsSync(targetDir) ? await readdir(targetDir) : []) {
    if (existing.endsWith('.png')) await unlink(resolve(targetDir, existing));
  }

  const results = [];
  for (const asset of assets) {
    if (!asset.imageRef) {
      results.push({ ...asset, ok: false, reason: 'no layer in the file matches this alias' });
      continue;
    }
    const from = resolve(sourceDir, `${asset.imageRef}.png`);
    if (!existsSync(from)) {
      results.push({ ...asset, ok: false, reason: 'referenced but not downloaded' });
      continue;
    }
    const file = `${asset.name}.png`;
    await copyFile(from, resolve(targetDir, file));
    results.push({ ...asset, file, ok: true });
  }
  return results;
}

/** Emits a Dart class so asset paths are checked by the compiler, not typed by hand. */
export function generateAssetsDart(assets, { package: pkg = null } = {}) {
  const constants = assets
    .filter((a) => a.ok)
    .map((a) => {
      const identifier = a.name.replace(/_(\w)/g, (_, c) => c.toUpperCase());
      return `  /// Figma layer "${a.name}".\n` +
        `  static const String ${identifier} = '${pkg ? `packages/${pkg}/` : ''}assets/images/${a.file}';`;
    })
    .join('\n\n');

  return `// GENERATED FILE - do not edit.
// Source: the Figma file, via tools/figma-sync.
// Run "npm run all" in tools/figma-sync to regenerate.

/// Image assets bundled by this app, named after their Figma layers.
abstract final class SpdAssets {
${constants}
}
`;
}

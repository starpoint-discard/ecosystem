#!/usr/bin/env node
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { resolve } from 'node:path';
import { loadEnv, requireEnv, REPO_ROOT, DESIGN_DIR, CACHE_DIR } from './src/env.mjs';
import { FigmaClient } from './src/figma.mjs';
import { extractTokens } from './src/tokens.mjs';
import { extractScreens, screenText } from './src/screens.mjs';
import {
  downloadImageFills,
  exportIcons,
  exportScreenshots,
  collectMaterialSymbols,
} from './src/assets.mjs';
import { generateDart, generateCss, checkContrast, writeFileEnsured } from './src/generate.mjs';
import { renderAppPreview } from './src/preview.mjs';
import { copyNamedAssets, generateAssetsDart } from './src/named-assets.mjs';

const FILE_CACHE = resolve(CACHE_DIR, 'file.json');
const TOKENS_JSON = resolve(DESIGN_DIR, 'tokens.json');
// design/tokens.json is authored by hand and is the source of truth for the design
// system. The Figma extract goes to the file below, as reference only, so a pull can
// never silently overwrite the authored palette.
const FIGMA_TOKENS_JSON = resolve(DESIGN_DIR, 'tokens.figma.json');
const SCREENS_DIR = resolve(DESIGN_DIR, 'screens');
const ASSETS_DIR = resolve(DESIGN_DIR, 'assets');

// Each app is standalone and carries its own copy of the design layer, so the
// generated files are written into every app rather than into a shared package.
// This is what keeps duplication from turning into drift: nothing here is typed
// by hand in either app.
const FLUTTER_APPS = ['starpoint_discard_userapp', 'starpoint_discard_riderapp'];
const appPath = (app, ...parts) => resolve(REPO_ROOT, app, ...parts);
const CSS_OUT = resolve(REPO_ROOT, 'starpoint_discard_admin/src/styles/tokens.css');

const log = (...a) => console.log('[figma-sync]', ...a);

function client() {
  const env = loadEnv();
  return new FigmaClient(requireEnv(env, 'FIGMA_TOKEN'), requireEnv(env, 'FIGMA_FILE_KEY'));
}

async function loadFile({ refresh = false } = {}) {
  if (!refresh && existsSync(FILE_CACHE)) {
    return JSON.parse(await readFile(FILE_CACHE, 'utf8'));
  }
  log('pulling file from Figma...');
  const file = await client().file();
  await mkdir(CACHE_DIR, { recursive: true });
  await writeFile(FILE_CACHE, JSON.stringify(file), 'utf8');
  log(`cached ${(JSON.stringify(file).length / 1e6).toFixed(1)} MB to design/.cache/file.json`);
  return file;
}

async function cmdPull() {
  const file = await loadFile({ refresh: true });
  log(`file "${file.name}", version ${file.version}, modified ${file.lastModified}`);
  for (const canvas of file.document.children ?? []) {
    log(`  canvas "${canvas.name}": ${(canvas.children ?? []).length} frames`);
  }
}

async function cmdTokens() {
  const tokens = extractTokens(await loadFile());
  await writeFileEnsured(FIGMA_TOKENS_JSON, `${JSON.stringify(tokens, null, 2)}\n`);
  log('wrote design/tokens.figma.json (reference only; design/tokens.json is authored)');
  log(
    `tokens: ${Object.keys(tokens.palette).length} palette, ` +
      `${Object.keys(tokens.typography).length} text styles, ` +
      `${tokens.spacing.length} spacing, ${tokens.radii.length} radii, ` +
      `${tokens.shadows.length} shadows`,
  );
  log(`fonts: ${tokens.fontFamilies.join(', ')}`);
  return tokens;
}

async function cmdScreens() {
  const screens = extractScreens(await loadFile());
  await mkdir(SCREENS_DIR, { recursive: true });

  const index = [];
  for (const screen of screens) {
    await writeFile(
      resolve(SCREENS_DIR, `${screen.app}__${screen.slug}.json`),
      `${JSON.stringify(screen, null, 2)}\n`,
      'utf8',
    );
    index.push({
      app: screen.app,
      slug: screen.slug,
      name: screen.name,
      id: screen.id,
      size: [screen.width, screen.height],
      text: screenText(screen),
    });
  }
  await writeFile(
    resolve(SCREENS_DIR, 'index.json'),
    `${JSON.stringify(index, null, 2)}\n`,
    'utf8',
  );
  const byApp = index.reduce((a, s) => ({ ...a, [s.app]: (a[s.app] ?? 0) + 1 }), {});
  log('screens:', Object.entries(byApp).map(([k, v]) => `${k}=${v}`).join(' '));
  return screens;
}

async function cmdAssets() {
  const file = await loadFile();
  const api = client();

  log('downloading image fills...');
  const images = await downloadImageFills(api, file, resolve(ASSETS_DIR, 'images'));
  log(`  images: ${images.filter((r) => r.ok).length}/${images.length}`);

  log('exporting icons as svg...');
  const icons = await exportIcons(api, file, resolve(ASSETS_DIR, 'icons'), {
    onProgress: (done, total) => process.stdout.write(`\r  rendering ${done}/${total}   `),
  });
  process.stdout.write('\r');
  log(`  icons: ${icons.filter((r) => r.ok).length}/${icons.length}`);

  log('exporting screen reference renders...');
  const screens = extractScreens(file);
  let shots = [];
  let renderNote = null;
  try {
    shots = await exportScreenshots(api, screens, resolve(ASSETS_DIR, 'screens'), {
      onProgress: (done, total) => process.stdout.write(`\r  rendering ${done}/${total}   `),
    });
    process.stdout.write('\r');
    log(`  renders: ${shots.filter((r) => r.ok).length}/${shots.length}`);
  } catch (err) {
    process.stdout.write('\r');
    if (err.name !== 'RateLimitError') throw err;
    // Reference renders are a convenience. The screen specs carry the geometry, text
    // and colours needed to build every screen, so a render limit must not fail the run.
    renderNote = err.message;
    log(`  SKIPPED: ${err.message}`);
    log('  build from design/screens/*.json instead; run "npm run preview" for visuals');
  }

  const symbols = collectMaterialSymbols(file);
  log(`  material symbols: ${symbols.length} distinct (rendered from the icon font)`);

  const manifest = {
    generatedAt: new Date().toISOString(),
    materialSymbols: symbols,
    images,
    icons,
    screens: shots,
    ...(renderNote && { renderNote }),
  };
  await writeFileEnsured(
    resolve(ASSETS_DIR, 'manifest.json'),
    `${JSON.stringify(manifest, null, 2)}\n`,
  );

  const failed = [...images, ...icons, ...shots].filter((r) => !r.ok);
  if (failed.length) log(`WARNING: ${failed.length} assets failed, see manifest.json`);
  return manifest;
}

async function cmdGenerate() {
  if (!existsSync(TOKENS_JSON)) {
    throw new Error(
      'design/tokens.json is missing. It is authored by hand, not generated, so it ' +
        'cannot be rebuilt from Figma. Restore it from git.',
    );
  }
  const tokens = JSON.parse(await readFile(TOKENS_JSON, 'utf8'));

  for (const app of FLUTTER_APPS) {
    await writeFileEnsured(appPath(app, 'lib/core/design/tokens.g.dart'), generateDart(tokens));
    log(`wrote ${app}/lib/core/design/tokens.g.dart`);
  }
  await writeFileEnsured(CSS_OUT, generateCss(tokens));
  log('wrote starpoint_discard_admin/src/styles/tokens.css');

  const results = checkContrast(tokens);
  for (const r of results) {
    log(`  contrast ${r.pass ? 'PASS' : 'FAIL'} [${r.theme}] ${r.label}: ${r.ratio}:1 (min ${r.min})`);
  }
  const failures = results.filter((r) => !r.pass);
  if (failures.length && !process.argv.includes('--no-strict')) {
    throw new Error(
      `${failures.length} contrast check(s) failed: ` +
        failures.map((r) => `${r.theme} ${r.label} ${r.ratio}:1 < ${r.min}`).join('; '),
    );
  }
}

async function cmdPreview() {
  const screens = extractScreens(await loadFile());
  const byApp = screens.reduce((acc, s) => {
    (acc[s.app] ??= []).push(s);
    return acc;
  }, {});
  const outDir = resolve(DESIGN_DIR, 'preview');
  for (const [app, appScreens] of Object.entries(byApp)) {
    await writeFileEnsured(resolve(outDir, `${app}.html`), renderAppPreview(app, appScreens));
    log(`wrote design/preview/${app}.html (${appScreens.length} screens)`);
  }
}

/**
 * Copies the artwork the apps use into spd_core under readable names and emits a
 * Dart class for it, so screens reference SpdAssets.tricycle rather than a hash.
 */
async function cmdNamedAssets() {
  const file = await loadFile();
  for (const app of FLUTTER_APPS) {
    const assets = await copyNamedAssets(file, {
      sourceDir: resolve(ASSETS_DIR, 'images'),
      targetDir: appPath(app, 'assets/images'),
    });
    await writeFileEnsured(
      appPath(app, 'lib/core/design/assets.g.dart'),
      generateAssetsDart(assets),
    );
    const ok = assets.filter((a) => a.ok).length;
    log(`${app}: ${ok}/${assets.length} named assets`);
    for (const missing of assets.filter((a) => !a.ok)) {
      log(`  MISSING ${missing.name}: ${missing.reason}`);
    }
  }
}

const COMMANDS = {
  pull: cmdPull,
  tokens: cmdTokens,
  screens: cmdScreens,
  assets: cmdAssets,
  generate: cmdGenerate,
  namedAssets: cmdNamedAssets,
  preview: cmdPreview,
  all: async () => {
    await cmdPull();
    await cmdTokens();
    await cmdScreens();
    await cmdAssets();
    await cmdGenerate();
    await cmdNamedAssets();
    await cmdPreview();
  },
};

const command = process.argv[2] ?? 'all';
const run = COMMANDS[command];
if (!run) {
  console.error(`Unknown command "${command}". Use: ${Object.keys(COMMANDS).join(', ')}`);
  process.exit(1);
}
run().catch((err) => {
  console.error('[figma-sync] failed:', err.message);
  process.exit(1);
});

import { mkdir, writeFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { resolve } from 'node:path';
import { walk } from './figma.mjs';
import { slugify } from './screens.mjs';

const GENERIC_NAME =
  /^(vector|rectangle|ellipse|line|group|frame|union|subtract|polygon|star|shape|component|mask group)[\s_\d()]*$/i;
const VECTOR_TYPES = new Set(['VECTOR', 'BOOLEAN_OPERATION', 'REGULAR_POLYGON', 'STAR']);
const CONTAINER_TYPES = new Set(['FRAME', 'GROUP', 'INSTANCE', 'COMPONENT']);

/**
 * The designer dropped Google Material Symbols straight into the file, so icon frames
 * are named like "arrow_back_ios_24dp_5F6368_FILL1_wght400_GRAD0_opsz24 2". Parsing
 * that gives the real symbol name, the fill style and the optical size, which lets the
 * apps render the icon font instead of shipping hundreds of near-identical SVGs.
 */
const MATERIAL_SYMBOL =
  /^([a-z][a-z0-9_]*?)_(\d+)dp_([0-9A-Fa-f]{3,6}|FFFF)_FILL(\d)_wght(\d+)_GRAD(-?\d+)_opsz(\d+)/;

export function parseMaterialSymbol(name) {
  const m = MATERIAL_SYMBOL.exec(name.trim());
  if (!m) return null;
  return {
    symbol: m[1],
    sizeDp: Number(m[2]),
    colorHint: m[3] === 'FFFF' ? '#ffffff' : `#${m[3]}`,
    filled: m[4] === '1',
    weight: Number(m[5]),
    grade: Number(m[6]),
    opticalSize: Number(m[7]),
  };
}

/** Distinct Material Symbols used anywhere, with where each one appears. */
export function collectMaterialSymbols(file) {
  const found = new Map();
  walk(file.document, (node) => {
    const parsed = parseMaterialSymbol(node.name);
    if (!parsed) return;
    const entry = found.get(parsed.symbol) ?? { ...parsed, count: 0, nodeIds: [] };
    entry.count++;
    entry.filled ||= parsed.filled;
    if (entry.nodeIds.length < 3) entry.nodeIds.push(node.id);
    found.set(parsed.symbol, entry);
  });
  return [...found.values()].sort((a, b) => b.count - a.count);
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function download(url, dest, { retries = 4 } = {}) {
  for (let attempt = 0; attempt <= retries; attempt++) {
    if (attempt > 0) await sleep(2 ** attempt * 400);
    try {
      const res = await fetch(url, { signal: AbortSignal.timeout(120_000) });
      if (!res.ok) continue;
      await writeFile(dest, Buffer.from(await res.arrayBuffer()));
      return true;
    } catch {
      // retry
    }
  }
  return false;
}

/** Runs async tasks with bounded concurrency so downloads do not stampede. */
async function pool(items, limit, worker) {
  const results = [];
  let cursor = 0;
  await Promise.all(
    Array.from({ length: Math.min(limit, items.length) }, async () => {
      while (cursor < items.length) {
        const i = cursor++;
        results[i] = await worker(items[i], i);
      }
    }),
  );
  return results;
}

/**
 * Picks the nodes worth exporting as standalone icons: named vector art and
 * component instances, deduped by name so the 833 raw vector nodes collapse into a
 * usable icon set rather than 833 near-identical files.
 */
export function collectIconNodes(file, { maxSize = 200 } = {}) {
  const seen = new Map();

  // A container counts as icon art when everything inside it is vector geometry.
  // Anything holding text is a card or a control, not an icon.
  const isPureVectorArt = (node) => {
    let vectors = 0;
    let ok = true;
    walk(node, (n) => {
      if (n === node) return;
      if (n.type === 'TEXT') ok = false;
      else if (VECTOR_TYPES.has(n.type) || n.type === 'ELLIPSE' || n.type === 'LINE') vectors++;
      else if (!CONTAINER_TYPES.has(n.type) && n.type !== 'RECTANGLE') ok = false;
    });
    return ok && vectors > 0;
  };

  walk(file.document, (node) => {
    const box = node.absoluteBoundingBox;
    if (!box || node.visible === false) return;
    if (box.width > maxSize || box.height > maxSize) return;
    if (box.width < 6 || box.height < 6) return;

    const material = parseMaterialSymbol(node.name);
    // Material Symbols render from the icon font, so exporting them would be waste.
    if (material) return;

    const isVector = VECTOR_TYPES.has(node.type);
    const isContainer = CONTAINER_TYPES.has(node.type);
    if (!isVector && !isContainer) return;
    if (GENERIC_NAME.test(node.name)) return;
    if (isContainer && !isPureVectorArt(node)) return;

    const key = slugify(node.name);
    if (!key || seen.has(key)) return;
    seen.set(key, { id: node.id, name: node.name, slug: key, type: node.type });
  });
  return [...seen.values()];
}

/** Every distinct image fill reference used anywhere in the file. */
export function collectImageRefs(file) {
  const refs = new Map();
  walk(file.document, (node) => {
    for (const paint of node.fills ?? []) {
      if (paint.type === 'IMAGE' && paint.imageRef && !refs.has(paint.imageRef)) {
        refs.set(paint.imageRef, { imageRef: paint.imageRef, node: node.name });
      }
    }
  });
  return [...refs.values()];
}

/**
 * Downloads every image the file stores, not only the ones currently referenced by a
 * visible fill. Hidden and swapped-out artwork is still design material worth keeping,
 * and the manifest records which node each image is actually used by.
 */
export async function downloadImageFills(client, file, outDir) {
  const usedBy = new Map(collectImageRefs(file).map((r) => [r.imageRef, r.node]));
  const { meta } = await client.imageFills();
  const refs = Object.keys(meta.images ?? {});
  await mkdir(outDir, { recursive: true });

  return pool(refs, 6, async (imageRef) => {
    const url = meta.images[imageRef];
    const fileName = `${imageRef}.png`;
    const ok = url ? await download(url, resolve(outDir, fileName)) : false;
    return {
      imageRef,
      file: fileName,
      node: usedBy.get(imageRef) ?? null,
      referenced: usedBy.has(imageRef),
      ok,
      ...(url ? {} : { reason: 'no url' }),
    };
  });
}

export async function exportIcons(client, file, outDir, { onProgress } = {}) {
  const nodes = collectIconNodes(file);
  await mkdir(outDir, { recursive: true });
  if (!nodes.length) return [];

  const urls = await client.renderBatched(
    nodes.map((n) => n.id),
    { format: 'svg' },
    { onProgress },
  );
  return pool(nodes, 8, async (node) => {
    const url = urls[node.id];
    if (!url) return { ...node, ok: false, reason: 'not rendered' };
    const fileName = `${node.slug}.svg`;
    const ok = await download(url, resolve(outDir, fileName));
    return { ...node, file: fileName, ok };
  });
}

/**
 * Full-frame PNG renders, used as the visual reference while building screens.
 * Renders and downloads batch by batch and skips files already on disk, so a run
 * interrupted by a rate limit resumes instead of starting over.
 */
export async function exportScreenshots(
  client,
  screens,
  outDir,
  { scale = 2, batchSize = 10, onProgress } = {},
) {
  await mkdir(outDir, { recursive: true });
  const fileNameFor = (s) => `${s.app}__${s.slug}.png`;

  const pending = screens.filter((s) => !existsSync(resolve(outDir, fileNameFor(s))));
  const done = screens.length - pending.length;
  const results = screens
    .filter((s) => existsSync(resolve(outDir, fileNameFor(s))))
    .map((s) => ({ slug: s.slug, file: fileNameFor(s), ok: true, cached: true }));

  for (let i = 0; i < pending.length; i += batchSize) {
    // Spacing lives here because each renderBatched call below covers a single batch,
    // so its own inter-batch delay would never fire.
    if (i > 0) await sleep(3000);
    const batch = pending.slice(i, i + batchSize);
    const urls = await client.renderBatched(
      batch.map((s) => s.id),
      { format: 'png', scale },
      { batchSize },
    );
    const batchResults = await pool(batch, 6, async (screen) => {
      const url = urls[screen.id];
      if (!url) return { slug: screen.slug, ok: false, reason: 'not rendered' };
      const fileName = fileNameFor(screen);
      const ok = await download(url, resolve(outDir, fileName));
      return { slug: screen.slug, file: fileName, ok };
    });
    results.push(...batchResults);
    onProgress?.(done + Math.min(i + batch.length, pending.length), screens.length);
  }
  return results;
}

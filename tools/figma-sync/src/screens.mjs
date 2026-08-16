import { toHex } from './figma.mjs';

/**
 * Flattens each top-level frame into a compact, buildable spec: relative geometry,
 * text content, and the visual properties needed to reproduce the screen. The raw
 * Figma node is far too verbose to read while implementing a widget.
 */

export const slugify = (s) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, 60) || 'frame';

const round = (n) => (typeof n === 'number' ? Math.round(n * 100) / 100 : undefined);

function paints(list) {
  const out = [];
  for (const p of list ?? []) {
    if (p.visible === false) continue;
    if (p.type === 'SOLID') {
      out.push({ type: 'solid', color: toHex(p.color, (p.opacity ?? 1) * (p.color.a ?? 1)) });
    } else if (p.type === 'IMAGE') {
      out.push({ type: 'image', imageRef: p.imageRef, scaleMode: p.scaleMode });
    } else if (p.type?.startsWith('GRADIENT')) {
      out.push({
        type: 'gradient',
        kind: p.type,
        stops: (p.gradientStops ?? []).map((s) => ({
          position: round(s.position),
          color: toHex(s.color, s.color.a ?? 1),
        })),
      });
    }
  }
  return out.length ? out : undefined;
}

function textSpec(node) {
  if (node.type !== 'TEXT') return undefined;
  const s = node.style ?? {};
  return {
    characters: node.characters,
    font: {
      family: s.fontFamily,
      weight: s.fontWeight,
      size: round(s.fontSize),
      lineHeight: round(s.lineHeightPx),
      letterSpacing: round(s.letterSpacing),
      align: s.textAlignHorizontal,
      valign: s.textAlignVertical,
      case: s.textCase,
      decoration: s.textDecoration,
    },
  };
}

function layoutSpec(node) {
  if (!node.layoutMode || node.layoutMode === 'NONE') return undefined;
  return {
    direction: node.layoutMode,
    gap: round(node.itemSpacing),
    padding: [
      round(node.paddingTop ?? 0),
      round(node.paddingRight ?? 0),
      round(node.paddingBottom ?? 0),
      round(node.paddingLeft ?? 0),
    ],
    align: node.counterAxisAlignItems,
    justify: node.primaryAxisAlignItems,
  };
}

function effectSpec(node) {
  const out = (node.effects ?? [])
    .filter((e) => e.visible !== false)
    .map((e) => ({
      type: e.type,
      color: e.color ? toHex(e.color, e.color.a ?? 1) : undefined,
      offset: e.offset ? [round(e.offset.x), round(e.offset.y)] : undefined,
      radius: round(e.radius),
      spread: round(e.spread),
    }));
  return out.length ? out : undefined;
}

function nodeSpec(node, origin) {
  const box = node.absoluteBoundingBox;
  const spec = {
    id: node.id,
    name: node.name,
    type: node.type,
    ...(box && {
      x: round(box.x - origin.x),
      y: round(box.y - origin.y),
      w: round(box.width),
      h: round(box.height),
    }),
    ...(node.opacity !== undefined && node.opacity !== 1 && { opacity: round(node.opacity) }),
    ...(node.visible === false && { hidden: true }),
    fills: paints(node.fills),
    strokes: paints(node.strokes),
    strokeWeight: node.strokeWeight || undefined,
    radius:
      typeof node.cornerRadius === 'number'
        ? round(node.cornerRadius)
        : node.rectangleCornerRadii?.map(round),
    clip: node.clipsContent || undefined,
    layout: layoutSpec(node),
    effects: effectSpec(node),
    text: textSpec(node),
  };
  for (const [k, v] of Object.entries(spec)) if (v === undefined) delete spec[k];

  const children = (node.children ?? [])
    .filter((c) => c.visible !== false)
    .map((c) => nodeSpec(c, origin));
  if (children.length) spec.children = children;
  return spec;
}

/** Returns one entry per top-level frame across the app canvases. */
export function extractScreens(file, { canvases = ['userapp', 'riderapp'] } = {}) {
  const screens = [];
  const usedSlugs = new Map();

  for (const canvas of file.document.children ?? []) {
    if (!canvases.includes(canvas.name)) continue;
    for (const frame of canvas.children ?? []) {
      const box = frame.absoluteBoundingBox;
      if (!box) continue;
      const base = slugify(frame.name);
      const n = (usedSlugs.get(base) ?? 0) + 1;
      usedSlugs.set(base, n);
      const slug = n === 1 ? base : `${base}_${n}`;

      screens.push({
        app: canvas.name,
        slug,
        name: frame.name,
        id: frame.id,
        width: round(box.width),
        height: round(box.height),
        background: paints(frame.fills ?? frame.background),
        tree: nodeSpec(frame, { x: box.x, y: box.y }),
      });
    }
  }
  return screens;
}

/** Every distinct string in a screen, in reading order. Useful for i18n extraction. */
export function screenText(screen) {
  const out = [];
  (function visit(n) {
    if (n.text?.characters) out.push(n.text.characters);
    (n.children ?? []).forEach(visit);
  })(screen.tree);
  return out;
}

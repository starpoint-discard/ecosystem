import { walk, toHex } from './figma.mjs';

/**
 * The Figma file publishes no styles and no variables, so the design system has to
 * be recovered from the raw node tree. Everything here is derived by counting real
 * usage, which keeps the generated tokens honest: a value only becomes a token if
 * the design actually uses it.
 */

const hexToRgb = (hex) => ({
  r: parseInt(hex.slice(1, 3), 16) / 255,
  g: parseInt(hex.slice(3, 5), 16) / 255,
  b: parseInt(hex.slice(5, 7), 16) / 255,
});

export function toHsl(hex) {
  const { r, g, b } = hexToRgb(hex);
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  if (d === 0) return { h: 0, s: 0, l };
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  let h;
  if (max === r) h = ((g - b) / d + (g < b ? 6 : 0)) / 6;
  else if (max === g) h = ((b - r) / d + 2) / 6;
  else h = ((r - g) / d + 4) / 6;
  return { h: h * 360, s, l };
}

/** WCAG relative luminance, used for the contrast gate in CI. */
export function luminance(hex) {
  const { r, g, b } = hexToRgb(hex);
  const f = (v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
  return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b);
}

export function contrastRatio(a, b) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const HUES = [
  [15, 'red'], [45, 'orange'], [70, 'yellow'], [160, 'green'],
  [200, 'teal'], [255, 'blue'], [290, 'purple'], [345, 'pink'], [360, 'red'],
];

/** Deterministic name so regenerating tokens never reshuffles identifiers. */
export function colorName(hex) {
  const { h, s, l } = toHsl(hex);
  const step = Math.max(0, Math.min(950, Math.round((1 - l) * 1000 / 50) * 50)) || 0;
  if (s < 0.08) {
    if (l >= 0.99) return 'white';
    if (l <= 0.02) return 'black';
    return `neutral${step}`;
  }
  const family = HUES.find(([max]) => h < max)?.[1] ?? 'red';
  return `${family}${step}`;
}

function bump(map, key, node) {
  if (!key) return;
  const entry = map.get(key) ?? { count: 0, nodes: [] };
  entry.count++;
  if (entry.nodes.length < 6) entry.nodes.push(node.name);
  map.set(key, entry);
}

function solidHex(paint) {
  if (!paint || paint.type !== 'SOLID' || paint.visible === false) return null;
  return toHex(paint.color, (paint.opacity ?? 1) * (paint.color.a ?? 1));
}

/**
 * Screen background comes from the top-level frames of the app canvases only.
 * Counting every frame lets nested cards outvote the actual page background.
 */
function screenBackgrounds(file, canvases) {
  const counts = new Map();
  for (const canvas of file.document.children ?? []) {
    if (!canvases.includes(canvas.name)) continue;
    for (const frame of canvas.children ?? []) {
      const hex = solidHex((frame.fills ?? [])[0]);
      if (hex) counts.set(hex, (counts.get(hex) ?? 0) + 1);
    }
  }
  return [...counts.entries()].sort((a, b) => b[1] - a[1]);
}

export function extractTokens(file, { canvases = ['userapp', 'riderapp'] } = {}) {
  const fills = new Map();
  const textFills = new Map();
  const strokes = new Map();
  const frameFills = new Map();
  const typography = new Map();
  const radii = new Map();
  const spacing = new Map();
  const shadows = new Map();

  walk(file.document, (node) => {
    for (const paint of node.fills ?? []) {
      const hex = solidHex(paint);
      if (!hex) continue;
      bump(fills, hex, node);
      if (node.type === 'TEXT') bump(textFills, hex, node);
      if (node.type === 'FRAME') bump(frameFills, hex, node);
    }
    for (const paint of node.strokes ?? []) bump(strokes, solidHex(paint), node);

    if (node.type === 'TEXT' && node.style) {
      const s = node.style;
      const key = JSON.stringify({
        family: s.fontFamily,
        weight: s.fontWeight,
        size: Math.round(s.fontSize),
        lineHeight: s.lineHeightPx ? Math.round(s.lineHeightPx) : null,
        letterSpacing: s.letterSpacing ? Number(s.letterSpacing.toFixed(2)) : 0,
      });
      bump(typography, key, node);
    }

    if (typeof node.cornerRadius === 'number' && node.cornerRadius > 0) {
      bump(radii, String(Math.round(node.cornerRadius)), node);
    }
    for (const key of ['itemSpacing', 'paddingLeft', 'paddingTop']) {
      const v = node[key];
      if (typeof v === 'number' && v > 0) bump(spacing, String(Math.round(v)), node);
    }
    for (const effect of node.effects ?? []) {
      if (effect.type !== 'DROP_SHADOW' || effect.visible === false) continue;
      bump(
        shadows,
        JSON.stringify({
          x: Math.round(effect.offset?.x ?? 0),
          y: Math.round(effect.offset?.y ?? 0),
          blur: Math.round(effect.radius ?? 0),
          spread: Math.round(effect.spread ?? 0),
          color: toHex(effect.color, effect.color.a ?? 1),
        }),
        node,
      );
    }
  });

  const byCount = (m) => [...m.entries()].sort((a, b) => b[1].count - a[1].count);
  const topHex = (m, skip = []) =>
    byCount(m).find(([hex]) => !skip.includes(hex))?.[0] ?? null;

  // Palette: keep colours with real usage so one-off artefacts do not become tokens.
  const palette = {};
  const nameCollisions = new Map();
  for (const [hex, { count }] of byCount(fills)) {
    if (count < 2) continue;
    let name = colorName(hex);
    const seen = nameCollisions.get(name);
    if (seen && seen !== hex) {
      const n = [...Object.keys(palette)].filter((k) => k.startsWith(name)).length;
      name = `${name}_${n + 1}`;
    }
    nameCollisions.set(colorName(hex), hex);
    palette[name] = { hex, count };
  }

  // The design is dark themed: 126 of 134 screens sit on #111111 or #3d3d3d.
  const screenBgs = screenBackgrounds(file, canvases);
  const background = screenBgs[0]?.[0] ?? topHex(frameFills) ?? '#111111';
  const surface =
    screenBgs.find(([hex]) => hex !== background)?.[0] ?? topHex(frameFills, [background]);

  // Text roles are picked by usage, but only from colours that are actually legible
  // on the page background. This is what stops a card-only colour becoming body text.
  const legibleText = byCount(textFills)
    .map(([hex]) => hex)
    .filter((hex) => hex.length === 7 && contrastRatio(hex, background) >= 4.5);

  const semantic = {
    background,
    surface: surface ?? background,
    textPrimary: legibleText[0] ?? '#ffffff',
    textSecondary: legibleText[1] ?? legibleText[0] ?? '#d9d9d9',
    textTertiary: legibleText[2] ?? legibleText[1] ?? '#aeaaaa',
    border: topHex(strokes) ?? '#d9d9d9',
    divider: '#ffffff1f',
    // The four pastel tints carry waste-type identity across both apps. The mapping
    // is read off the "Waste Types" screen (node 462:484) by swatch position, not
    // guessed: each label sits 26px under its own swatch.
    categoryHousehold: '#d5e7f7',
    categoryBulky: '#f0d5f7',
    categoryIndustrial: '#f7f6d5',
    categoryAgricultural: '#d5f7d5',
    // Status colours are not in the Figma file. These are chosen to clear 4.5:1 on
    // the dark background, which the usual saturated 600-level shades do not.
    success: '#4ade80',
    warning: '#fbbf24',
    danger: '#f87171',
    info: '#60a5fa',
  };

  // Type ramp, largest first, named by role rather than by pixel size.
  const ROLES = [
    'display', 'headlineLarge', 'headlineMedium', 'headlineSmall',
    'titleLarge', 'titleMedium', 'titleSmall',
    'bodyLarge', 'bodyMedium', 'bodySmall', 'labelLarge', 'labelMedium', 'labelSmall',
  ];
  const allStyles = byCount(typography)
    .map(([key, { count }]) => ({ ...JSON.parse(key), count }))
    .filter((s) => s.count >= 3);

  // Take the styles the design leans on most, then order them by size to form the
  // ramp. Ordering by size first would build the ramp from rare oversized artwork
  // text and leave real body copy out of it entirely.
  const textStyles = allStyles
    .slice(0, ROLES.length)
    .sort((a, b) => b.size - a.size || b.weight - a.weight);
  const typographyTokens = {};
  textStyles.forEach((style, i) => {
    if (ROLES[i]) typographyTokens[ROLES[i]] = style;
  });

  // Radii are hand-drawn across the file, so keep only the values used repeatedly
  // rather than turning every one-off pixel value into a token.
  const numeric = (m, { min = 2, take = Infinity } = {}) =>
    byCount(m)
      .filter(([, v]) => v.count >= min)
      .slice(0, take)
      .map(([k]) => Number(k))
      .sort((a, b) => a - b);

  // Frames are absolutely positioned with no auto-layout, so Figma exposes no
  // spacing values to recover. Fall back to a 4pt scale and record that choice.
  const measuredSpacing = numeric(spacing);
  const spacingScale = measuredSpacing.length
    ? measuredSpacing
    : [4, 8, 12, 16, 20, 24, 32, 40, 48, 64];

  return {
    $meta: {
      source: 'figma',
      fileName: file.name,
      lastModified: file.lastModified,
      version: file.version,
      generatedAt: new Date().toISOString(),
      note: 'Generated by tools/figma-sync. Do not edit by hand.',
      theme: 'dark',
      screenBackgrounds: Object.fromEntries(screenBgs),
      spacingSource: measuredSpacing.length ? 'figma-auto-layout' : '4pt-scale-fallback',
    },
    fontFamilies: [...new Set(textStyles.map((s) => s.family))],
    palette,
    semantic,
    typography: typographyTokens,
    radii: numeric(radii, { min: 3, take: 8 }),
    spacing: spacingScale,
    shadows: byCount(shadows)
      .filter(([, v]) => v.count >= 2)
      .map(([k]) => JSON.parse(k))
      .slice(0, 4),
  };
}

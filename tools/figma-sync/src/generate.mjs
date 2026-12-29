import { mkdir, writeFile } from 'node:fs/promises';
import { dirname } from 'node:path';
import { contrastRatio } from './tokens.mjs';

const BANNER = () =>
  'GENERATED FILE - do not edit.\nSource: design/tokens.json, which is AUTHORED BY HAND.\nRun "npm run generate" in tools/figma-sync to regenerate.';

const camel = (s) => s.replace(/[_-](\w)/g, (_, c) => c.toUpperCase());
const kebab = (s) => s.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`);

/** #rrggbb or #rrggbbaa -> Dart 0xAARRGGBB literal. */
function dartColor(hex) {
  const h = hex.replace('#', '');
  const rgb = h.slice(0, 6);
  const alpha = h.length === 8 ? h.slice(6, 8) : 'ff';
  return `0x${alpha}${rgb}`.toUpperCase().replace('0X', '0x');
}

// Flutter only defines w100..w900, so snap any out-of-range weight into that set.
const dartWeight = (w) =>
  `FontWeight.w${Math.min(900, Math.max(100, Math.round((w ?? 400) / 100) * 100))}`;

function dartTextStyle(name, s) {
  const parts = [
    `fontFamily: '${s.family}'`,
    `fontSize: ${s.size.toFixed(1)}`,
    `fontWeight: ${dartWeight(s.weight)}`,
  ];
  if (s.lineHeight && s.size) parts.push(`height: ${(s.lineHeight / s.size).toFixed(3)}`);
  if (s.letterSpacing) parts.push(`letterSpacing: ${s.letterSpacing}`);
  return (
    `  /// ${s.family} ${s.weight} ${s.size}px over ${s.lineHeight}px.\n` +
    `  static const TextStyle ${name} = TextStyle(\n    ${parts.join(',\n    ')},\n  );`
  );
}

const colorClass = (doc, name, entries) =>
  `/// ${doc}\nabstract final class ${name} {\n` +
  entries
    .map(([k, hex]) => `  static const Color ${camel(k)} = Color(${dartColor(hex)}); // ${hex}`)
    .join('\n') +
  '\n}';

/**
 * A data class holding one theme's colour roles, with a const instance per theme.
 *
 * Generated rather than hand written because the two themes must carry exactly the
 * same role names: a role present in one and missing from the other is a component
 * that cannot be themed, and that is the kind of gap nobody notices until the light
 * theme ships unreadable.
 */
function paletteClass(tokens) {
  const roles = Object.keys(tokens.semantic);
  const field = (r) => `  final Color ${r};`;
  const param = (r) => `    required this.${r},`;
  const arg = (cls, r) => `    ${r}: ${cls}.${r},`;
  return `class SpdPalette {
  const SpdPalette({
${roles.map(param).join('\n')}
  });

${roles.map(field).join('\n')}

  /// Roles for the dark theme, which is the default.
  static const SpdPalette dark = SpdPalette(
${roles.map((r) => arg('SpdColors', r)).join('\n')}
  );

  /// Roles for the light theme.
  static const SpdPalette light = SpdPalette(
${roles.map((r) => arg('SpdColorsLight', r)).join('\n')}
  );
}`;
}

export function generateDart(tokens) {
  // Semantic names win over palette names, so a role can reuse a palette hex
  // without the palette entry shadowing it.
  const dark = { ...tokens.semantic };
  for (const [name, { hex }] of Object.entries(tokens.palette)) dark[name] ??= hex;

  const light = { ...tokens.semanticLight };
  for (const [name, { hex }] of Object.entries(tokens.palette)) light[name] ??= hex;

  const typeLines = Object.entries(tokens.typography)
    .map(([name, style]) => dartTextStyle(name, style))
    .join('\n\n');

  const spacingLines = tokens.spacing
    .map((v) => `  static const double s${v} = ${v.toFixed(1)};`)
    .join('\n');

  const radiusLines = tokens.radii
    .map((v) => `  static const double r${v} = ${v.toFixed(1)};`)
    .join('\n');

  const shadowLines = tokens.shadows
    .map(
      (s, i) =>
        `  static const BoxShadow shadow${i + 1} = BoxShadow(\n` +
        `    color: Color(${dartColor(s.color)}),\n` +
        `    offset: Offset(${s.x.toFixed(1)}, ${s.y.toFixed(1)}),\n` +
        `    blurRadius: ${s.blur.toFixed(1)},\n` +
        `    spreadRadius: ${s.spread.toFixed(1)},\n  );`,
    )
    .join('\n');

  const glassLines = Object.entries(tokens.glass)
    .map(([k, v]) =>
      typeof v === 'number'
        ? `  static const double ${camel(k)} = ${v.toFixed(1)};`
        : `  static const Color ${camel(k)} = Color(${dartColor(v)}); // ${v}`,
    )
    .join('\n');

  const darkDoc =
    'Colour roles for the dark theme, which is the default. Every name here also\n' +
    '/// exists on [SpdColorsLight], so a component can be themed without branching.';

  return `// ${BANNER().split('\n').join('\n// ')}
// ${tokens.$meta.name} v${tokens.$meta.version}.

import 'package:flutter/painting.dart';

${colorClass(darkDoc, 'SpdColors', Object.entries(dark))}

${colorClass(
  'Colour roles for the light theme. Mirrors every name on [SpdColors].',
  'SpdColorsLight',
  Object.entries(light),
)}

/// Translucent surface tokens for the glass treatment used by the floating
/// navigation bar, sheets and map overlays. Blur values are sigma, not radius.
abstract final class SpdGlass {
${glassLines}
}

${paletteClass(tokens)}

/// Type ramp. Fonts in use: ${tokens.fontFamilies.join(', ')}.
abstract final class SpdText {
${typeLines}
}

/// Spacing scale, in logical pixels.
abstract final class SpdSpacing {
${spacingLines}
}

/// Corner radii, in logical pixels. [r999] is a pill.
abstract final class SpdRadius {
${radiusLines}
}

/// Elevation shadows, softest first. [shadow5] and [shadow6] carry the floating
/// navigation bar and modal surfaces.
abstract final class SpdShadows {
${shadowLines}
}
`;
}

export function generateCss(tokens) {
  const line = (prefix, name, value) => `  --spd-${prefix}-${name}: ${value};`;

  const semanticBlock = (obj) =>
    Object.entries(obj)
      .map(([n, hex]) => line('color', kebab(n), hex))
      .join('\n');

  const glassBlock = (filter = () => true) =>
    Object.entries(tokens.glass)
      .filter(([k]) => filter(k))
      .map(([k, v]) => line('glass', kebab(k), typeof v === 'number' ? `${v}px` : v))
      .join('\n');

  const palette = Object.entries(tokens.palette)
    .map(([n, { hex }]) => line('palette', kebab(n).replace(/_/g, '-'), hex))
    .join('\n');
  const spacing = tokens.spacing.map((v) => line('space', v, `${v}px`)).join('\n');
  const radii = tokens.radii.map((v) => line('radius', v, `${v}px`)).join('\n');
  const shadows = tokens.shadows
    .map((s, i) => line('shadow', i + 1, `${s.x}px ${s.y}px ${s.blur}px ${s.spread}px ${s.color}`))
    .join('\n');
  const type = Object.entries(tokens.typography)
    .map(([name, s]) => {
      const k = kebab(name);
      return [
        line('font', `${k}-family`, `'${s.family}', system-ui, sans-serif`),
        line('font', `${k}-size`, `${s.size}px`),
        line('font', `${k}-weight`, s.weight),
        s.lineHeight ? line('font', `${k}-line-height`, (s.lineHeight / s.size).toFixed(3)) : null,
        s.letterSpacing ? line('font', `${k}-letter-spacing`, `${s.letterSpacing}px`) : null,
      ]
        .filter(Boolean)
        .join('\n');
    })
    .join('\n');

  // Light overrides only need the roles and the tints that actually change.
  const isThemedGlass = (k) =>
    k.startsWith('tint') || k.startsWith('border') || k.startsWith('highlight');

  return `/* ${BANNER()} */
/* ${tokens.$meta.name} v${tokens.$meta.version}. */

/* Dark is the default theme. Light reuses every token name below, so no component
   ever has to branch on the active theme: set data-theme="light" on the root.

   Three selectors, in this order, and the order is the point:
     :root                                  dark, the default
     :root[data-theme='light']              an explicit choice of light
     prefers-color-scheme + :not([dark])    the system's preference

   The last one is what makes the console follow the operating system before any
   script has run, and with scripting off entirely. It excludes an explicit dark
   choice so that choice is not overridden by a light desktop, and it cannot
   fight the explicit light selector because both set the same values. */
:root {
  color-scheme: dark;
${semanticBlock(tokens.semantic)}

${palette}

${spacing}

${radii}

${shadows}

${glassBlock()}

${type}
}

:root[data-theme='light'] {
  color-scheme: light;
${semanticBlock(tokens.semanticLight)}
${glassBlock(isThemedGlass)}
}

/* The system's preference, for the first paint and for no-script. An explicit
   data-theme always wins, which is why the dark choice is excluded here rather
   than relying on source order. */
@media (prefers-color-scheme: light) {
  :root:not([data-theme='dark']) {
    color-scheme: light;
${semanticBlock(tokens.semanticLight)
  .split('\n')
  .map((l) => `  ${l}`)
  .join('\n')}
${glassBlock(isThemedGlass)
  .split('\n')
  .map((l) => `  ${l}`)
  .join('\n')}
  }
}
`;
}

/**
 * Fails the build when a text colour cannot legally sit on a surface it is used on.
 * Both themes are checked, because a light theme nobody verified is a light theme
 * that ships unreadable.
 */
export function checkContrast(tokens, { minBody = 4.5, minLarge = 3 } = {}) {
  const themes = { dark: tokens.semantic, light: tokens.semanticLight };
  const results = [];
  for (const [theme, t] of Object.entries(themes)) {
    const checks = [
      ['textPrimary on background', t.textPrimary, t.background, minBody],
      ['textPrimary on surface', t.textPrimary, t.surface, minBody],
      ['textSecondary on background', t.textSecondary, t.background, minBody],
      ['textSecondary on surface', t.textSecondary, t.surface, minBody],
      ['textTertiary on background', t.textTertiary, t.background, minLarge],
      ['primaryText on primary', t.primaryText, t.primary, minBody],
      ['accentText on accent', t.accentText, t.accent, minBody],
      ['primary on background', t.primary, t.background, minLarge],
      ['success on background', t.success, t.background, minLarge],
      ['warning on background', t.warning, t.background, minLarge],
      ['danger on background', t.danger, t.background, minLarge],
      ['info on background', t.info, t.background, minLarge],
      ['categoryHousehold on background', t.categoryHousehold, t.background, minLarge],
      ['categoryBulky on background', t.categoryBulky, t.background, minLarge],
      ['categoryIndustrial on background', t.categoryIndustrial, t.background, minLarge],
      ['categoryAgricultural on background', t.categoryAgricultural, t.background, minLarge],
    ];
    for (const [label, fg, bg, min] of checks) {
      const ratio = Number(contrastRatio(fg, bg).toFixed(2));
      results.push({ theme, label, fg, bg, ratio, min, pass: ratio >= min });
    }
  }
  return results;
}

export async function writeFileEnsured(path, contents) {
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, contents, 'utf8');
}

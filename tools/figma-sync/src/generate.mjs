import { mkdir, writeFile } from 'node:fs/promises';
import { dirname } from 'node:path';
import { contrastRatio } from './tokens.mjs';

const BANNER = (extra = '') =>
  `GENERATED FILE - do not edit.\nSource: design/tokens.json (produced by tools/figma-sync).\nRun "npm run all" in tools/figma-sync to regenerate.${extra}`;

const camel = (s) => s.replace(/[_-](\w)/g, (_, c) => c.toUpperCase());

/** #rrggbb or #rrggbbaa -> Dart 0xAARRGGBB literal. */
function dartColor(hex) {
  const h = hex.replace('#', '');
  const rgb = h.slice(0, 6);
  const alpha = h.length === 8 ? h.slice(6, 8) : 'ff';
  return `0x${alpha}${rgb}`.toUpperCase().replace('0X', '0x');
}

// Flutter only defines w100..w900, so snap out-of-range Figma weights into that set.
const dartWeight = (w) =>
  `FontWeight.w${Math.min(900, Math.max(100, Math.round((w ?? 400) / 100) * 100))}`;

/**
 * Fonts bundled by a package must be referenced as "packages/<pkg>/<family>", or they
 * resolve to nothing when the style is used from either app rather than from inside
 * spd_core itself.
 */
const FONT_PACKAGE = null;

function dartTextStyle(name, s) {
  const parts = [
    FONT_PACKAGE ? `fontFamily: 'packages/${FONT_PACKAGE}/${s.family}'` : `fontFamily: '${s.family}'`,
    `fontSize: ${s.size.toFixed(1)}`,
    `fontWeight: ${dartWeight(s.weight)}`,
  ];
  if (s.lineHeight && s.size) parts.push(`height: ${(s.lineHeight / s.size).toFixed(3)}`);
  if (s.letterSpacing) parts.push(`letterSpacing: ${s.letterSpacing}`);
  return `  /// ${s.family} ${s.weight} ${s.size}px, used ${s.count} times in Figma.\n` +
    `  static const TextStyle ${name} = TextStyle(\n    ${parts.join(',\n    ')},\n  );`;
}

export function generateDart(tokens) {
  const colors = { ...tokens.semantic };
  for (const [name, { hex }] of Object.entries(tokens.palette)) colors[name] ??= hex;

  const colorLines = Object.entries(colors)
    .map(([name, hex]) => `  static const Color ${camel(name)} = Color(${dartColor(hex)}); // ${hex}`)
    .join('\n');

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

  return `// ${BANNER().split('\n').join('\n// ')}
// Figma file "${tokens.$meta.fileName}" version ${tokens.$meta.version}.

import 'package:flutter/painting.dart';

/// Colour tokens recovered from real usage in the Figma file.
abstract final class SpdColors {
${colorLines}
}

/// Type ramp. Fonts in use: ${tokens.fontFamilies.join(', ')}.
abstract final class SpdText {
${typeLines}
}

/// Spacing scale, in logical pixels.
abstract final class SpdSpacing {
${spacingLines}
}

/// Corner radii, in logical pixels.
abstract final class SpdRadius {
${radiusLines}
}

/// Elevation shadows.
abstract final class SpdShadows {
${shadowLines}
}
`;
}

export function generateCss(tokens) {
  const line = (prefix, name, value) => `  --spd-${prefix}-${name}: ${value};`;

  const semantic = Object.entries(tokens.semantic)
    .map(([n, hex]) => line('color', n.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`), hex))
    .join('\n');
  const palette = Object.entries(tokens.palette)
    .map(([n, { hex }]) => line('palette', n.replace(/_/g, '-'), hex))
    .join('\n');
  const spacing = tokens.spacing.map((v) => line('space', v, `${v}px`)).join('\n');
  const radii = tokens.radii.map((v) => line('radius', v, `${v}px`)).join('\n');
  const shadows = tokens.shadows
    .map((s, i) => line('shadow', i + 1, `${s.x}px ${s.y}px ${s.blur}px ${s.spread}px ${s.color}`))
    .join('\n');
  const type = Object.entries(tokens.typography)
    .map(([name, s]) => {
      const kebab = name.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`);
      return [
        line('font', `${kebab}-family`, `'${s.family}', system-ui, sans-serif`),
        line('font', `${kebab}-size`, `${s.size}px`),
        line('font', `${kebab}-weight`, s.weight),
        s.lineHeight ? line('font', `${kebab}-line-height`, (s.lineHeight / s.size).toFixed(3)) : null,
      ]
        .filter(Boolean)
        .join('\n');
    })
    .join('\n');

  return `/* ${BANNER()} */
/* Figma file "${tokens.$meta.fileName}" version ${tokens.$meta.version}. */

:root {
${semantic}

${palette}

${spacing}

${radii}

${shadows}

${type}
}

/* The Figma design is dark themed, so the tokens above are the dark theme and it is
   the default. Light is the opt-in alternate and reuses every token name, so no
   component ever has to branch on the active theme. */
:root[data-theme='light'] {
  --spd-color-background: #ffffff;
  --spd-color-surface: #f4f4f5;
  --spd-color-text-primary: #111111;
  --spd-color-text-secondary: #3d3d3d;
  --spd-color-text-tertiary: #6f6f6f;
  --spd-color-border: #d9d9d9;
  --spd-color-divider: #0000001f;
  --spd-color-success: #15803d;
  --spd-color-warning: #b45309;
  --spd-color-danger: #b91c1c;
  --spd-color-info: #1d4ed8;
}
`;
}

/**
 * Fails the build when a text colour cannot legally sit on its background.
 * Runs in CI so a token change can never silently break accessibility.
 */
export function checkContrast(tokens, { minBody = 4.5, minLarge = 3 } = {}) {
  const { background, surface, textPrimary, textSecondary, textTertiary } = tokens.semantic;
  const checks = [
    ['textPrimary on background', textPrimary, background, minBody],
    ['textPrimary on surface', textPrimary, surface, minBody],
    ['textSecondary on background', textSecondary, background, minBody],
    ['textTertiary on background', textTertiary, background, minLarge],
  ];
  return checks.map(([label, fg, bg, min]) => {
    const ratio = Number(contrastRatio(fg, bg).toFixed(2));
    return { label, fg, bg, ratio, min, pass: ratio >= min };
  });
}

export async function writeFileEnsured(path, contents) {
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, contents, 'utf8');
}

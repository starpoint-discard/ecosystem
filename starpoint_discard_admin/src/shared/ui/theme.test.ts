import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import { THEME_KEY, themeChoiceFrom } from './theme';

const HERE = dirname(fileURLToPath(import.meta.url));
const TOKENS = resolve(HERE, '../../styles/tokens.css');
const THEME_SOURCE = resolve(HERE, 'theme.tsx');

const tokens = () => readFileSync(TOKENS, 'utf8');

/**
 * The console follows the operating system and remembers an explicit choice.
 *
 * Light existed in the tokens for a long time behind an opt-in attribute that
 * nothing ever set, with a comment saying the system preference was not honoured
 * because components still hardcoded dark values. Those are gone, so this holds
 * the line on the three things that would quietly undo it: the stylesheet losing
 * one of its selectors, an explicit choice being overridden by the desktop, and
 * the pre-paint script reading the wrong key.
 */
describe('theme choice', () => {
  it('reads the two explicit answers', () => {
    expect(themeChoiceFrom('light')).toBe('light');
    expect(themeChoiceFrom('dark')).toBe('dark');
  });

  it('treats everything else as following the system', () => {
    // Including a value a later version of the console wrote. An unrecognised
    // value must not be an error: that is a console that will not load because
    // of something in its own storage, which no amount of reloading clears.
    for (const stored of [null, undefined, '', 'system', 'sepia', 'DARK', '1']) {
      expect(themeChoiceFrom(stored)).toBe('system');
    }
  });
});

describe('the pre-paint script', () => {
  const source = () => readFileSync(THEME_SOURCE, 'utf8');

  it('reads the key the toggle writes, from the same constant', () => {
    // The script is a string of JavaScript the browser parses, while the toggle
    // is TypeScript React runs. Two copies of the key in two languages would
    // leave the console loading in the wrong theme and then correcting itself,
    // which is the flash the script exists to avoid, and a rename would only
    // break one side. So the script has to interpolate the constant rather
    // than spell the key out.
    const script = source();
    expect(script, 'the script spells the key out instead of interpolating it')
      .toMatch(/localStorage\.getItem\(\$\{JSON\.stringify\(THEME_KEY\)\}\)/);
    expect(script).toMatch(/localStorage\.setItem\(THEME_KEY, next\)/);
    expect(script).toMatch(/localStorage\.removeItem\(THEME_KEY\)/);
    // And the constant has to be the one this test, and anything else reading
    // the preference, agrees on.
    expect(THEME_KEY).toBe('spd.theme');
  });

  it('only ever stamps an explicit choice', () => {
    // Stamping "system" as an attribute value would break the stylesheet,
    // which expects no attribute at all in that case and would then fall
    // through to the dark default on a light desktop.
    const script = source();
    expect(script).toContain('m==="light"||m==="dark"');
    expect(script).toContain('setAttribute("data-theme",m)');
  });

  it('cannot throw, because it runs before anything can catch it', () => {
    // localStorage access throws outright when site data is blocked. An
    // uncaught throw in a head script stops HTML parsing where it stands.
    expect(source()).toMatch(/try\{var m=localStorage/);
    expect(source()).toMatch(/catch\(e\)\{\}/);
  });

  it('is inert on the client render, so it is not run twice', () => {
    expect(source()).toContain("typeof window === 'undefined' ? 'text/javascript' : 'text/plain'");
  });
});

describe('tokens.css', () => {
  it('defines dark on the root, as the default', () => {
    expect(tokens()).toMatch(/:root \{\n {2}color-scheme: dark;/);
  });

  it('defines light for an explicit choice', () => {
    expect(tokens()).toContain(":root[data-theme='light'] {");
  });

  it('follows the system when no choice has been made', () => {
    // This block is what makes the console match the desktop on the very first
    // paint, with no script and with scripting switched off.
    const css = tokens();
    expect(css).toContain('@media (prefers-color-scheme: light)');
    expect(css).toMatch(/@media \(prefers-color-scheme: light\) \{\n {2}:root:not\(\[data-theme='dark'\]\) \{/);
  });

  it('lets an explicit dark choice survive a light desktop', () => {
    // The :not() is the whole guard. Without it an operator who chose dark
    // would be handed light by their own desktop, with no way to override it.
    const css = tokens();
    const media = css.slice(css.indexOf('@media (prefers-color-scheme: light)'));
    expect(media).toContain(":root:not([data-theme='dark'])");
  });

  it('gives the system block the same roles as the explicit one', () => {
    // Two copies of the light palette in one file, so they have to be checked
    // against each other. A role defined in one and not the other is a console
    // that is half themed in exactly one of the two ways of reaching light.
    const css = tokens();
    const roles = (block: string) =>
      new Set([...block.matchAll(/--spd-color-([a-z0-9-]+):/g)].map((m) => m[1]));

    const explicitStart = css.indexOf(":root[data-theme='light'] {");
    const mediaStart = css.indexOf('@media (prefers-color-scheme: light)');
    expect(explicitStart).toBeGreaterThan(-1);
    expect(mediaStart).toBeGreaterThan(explicitStart);

    const explicit = roles(css.slice(explicitStart, mediaStart));
    const followed = roles(css.slice(mediaStart));
    expect(explicit.size).toBeGreaterThan(20);
    expect([...followed]).toEqual([...explicit]);
  });

  it('actually changes the colours, rather than renaming them', () => {
    // A light block that merely repeated the dark values would satisfy every
    // structural assertion above and still render white on white.
    const css = tokens();
    const value = (block: string, role: string) =>
      block.match(new RegExp(`--spd-color-${role}: (#[0-9a-f]+);`))?.[1];

    const dark = css.slice(0, css.indexOf(":root[data-theme='light'] {"));
    const light = css.slice(
      css.indexOf(":root[data-theme='light'] {"),
      css.indexOf('@media (prefers-color-scheme: light)'),
    );

    for (const role of ['background', 'surface', 'text-primary', 'border']) {
      const a = value(dark, role);
      const b = value(light, role);
      expect(a, `dark is missing ${role}`).toBeTruthy();
      expect(b, `light is missing ${role}`).toBeTruthy();
      expect(b, `${role} is the same in both themes`).not.toBe(a);
    }
  });

  it('sets color-scheme in every theme, so native controls follow', () => {
    // Scrollbars, date pickers and form controls are painted by the browser,
    // not by us. Without this they stay light under a dark console.
    const css = tokens();
    expect(css.match(/color-scheme: (dark|light);/g)?.length).toBe(3);
  });
});

describe('the console has no colours that cannot follow the theme', () => {
  it('uses no hardcoded black or white', () => {
    // A black alpha or a bare white is a value that is correct in exactly one
    // theme. The scrim, the modal backdrops and the map popup were all of them,
    // and every one looked deliberate until the other theme was turned on.
    const files = import.meta.glob('../../**/*.tsx', {
      eager: true,
      query: '?raw',
      import: 'default',
    }) as Record<string, string>;

    const offenders: string[] = [];
    for (const [path, source] of Object.entries(files)) {
      if (path.endsWith('.test.tsx')) continue;
      for (const [index, line] of source.split('\n').entries()) {
        // Class names only. A comment mentioning the colour, or a hint telling
        // an operator what a hex field expects, is not a painted value.
        if (/\b(bg|text|border|ring|fill|stroke)-(black|white)(\/\d+)?\b/.test(line)) {
          offenders.push(`${path}:${index + 1}  ${line.trim()}`);
        }
      }
    }
    expect(offenders, offenders.join('\n')).toEqual([]);
  });
});

#!/usr/bin/env node
/**
 * Fails the build when banned characters appear in tracked source or content.
 *
 * Em dashes are banned by project instruction. Smart quotes are included
 * because they arrive with copy pasted design text and break as often as they
 * help: they defeat naive string matching, render inconsistently in terminals
 * and logs, and in Dart they are ordinary characters that silently differ from
 * the ASCII quote a developer would type when searching for the same string.
 *
 * Written in Node rather than as a grep pipeline because `grep -P` refuses
 * multibyte patterns in some locales and then reports nothing found, which
 * makes the check quietly pass while testing nothing.
 */
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { extname } from 'node:path';

const BANNED = [
  ['—', 'em dash', '-'],
  ['–', 'en dash', '-'],
  ['‘', 'left single quote', "'"],
  ['’', 'right single quote', "'"],
  ['“', 'left double quote', '"'],
  ['”', 'right double quote', '"'],
  ['…', 'ellipsis', '...'],
];

const SKIP_EXTENSIONS = new Set([
  '.png', '.jpg', '.jpeg', '.webp', '.gif', '.ico',
  '.ttf', '.otf', '.woff', '.woff2',
  '.lock', '.pbxproj',
]);

const SKIP_PATHS = [
  // The Figma dump is a verbatim record of someone else's file; rewriting its
  // punctuation would make it stop matching the design it came from.
  /^design\//,
  // This file has to contain the characters it bans.
  /^tools\/check-characters\.mjs$/,
  // Written and rewritten by `next dev` on every run, so editing it is futile.
  /AGENTS\.md$/,
];

/**
 * Some code legitimately contains a banned character: normalising an en dash
 * to a hyphen requires writing the en dash. A trailing marker allows that one
 * line, so the rule stays enforced everywhere else rather than being weakened
 * globally to accommodate a handful of cases.
 */
const ALLOW_MARKER = 'allow-banned-character';

const files = execFileSync('git', ['ls-files'], { encoding: 'utf8' })
  .split('\n')
  .filter(Boolean)
  .filter((file) => !SKIP_EXTENSIONS.has(extname(file).toLowerCase()))
  .filter((file) => !SKIP_PATHS.some((pattern) => pattern.test(file)));

let violations = 0;

for (const file of files) {
  let contents;
  try {
    contents = readFileSync(file, 'utf8');
  } catch {
    continue;
  }

  const lines = contents.split(/\r?\n/);
  lines.forEach((line, index) => {
    if (line.includes(ALLOW_MARKER)) return;
    for (const [character, name, replacement] of BANNED) {
      const column = line.indexOf(character);
      if (column === -1) continue;
      violations++;
      console.error(
        `${file}:${index + 1}:${column + 1}  ${name} found, use ${replacement} instead`,
      );
      console.error(`  ${line.trim().slice(0, 100)}`);
    }
  });
}

if (violations > 0) {
  console.error(`\n${violations} banned character(s) across ${files.length} tracked files.`);
  process.exit(1);
}

console.log(`No banned characters in ${files.length} tracked files.`);

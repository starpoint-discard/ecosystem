#!/usr/bin/env node
/**
 * Renders the email templates and uploads the auth ones to Supabase.
 *
 *   node scripts/emails.mjs build     write rendered HTML to emails/dist
 *   node scripts/emails.mjs upload    push the six auth templates to the project
 *   node scripts/emails.mjs preview   one page showing every template
 *
 * The auth templates are stored on the Supabase project rather than in a
 * repository the mail server can read, so uploading is how they take effect.
 * Keeping the source here and pushing it means the templates are reviewable and
 * diffable rather than living only in a dashboard textarea.
 */
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { templates, AUTH_TEMPLATES } from '../emails/templates.mjs';

const BACKEND = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const REPO = resolve(BACKEND, '..');
const DIST = resolve(BACKEND, 'emails/dist');

function loadEnv() {
  const out = {};
  const file = resolve(REPO, '.env');
  if (existsSync(file)) {
    for (const raw of readFileSync(file, 'utf8').split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#')) continue;
      const eq = line.indexOf('=');
      if (eq > 0) out[line.slice(0, eq).trim()] = line.slice(eq + 1).trim();
    }
  }
  return { ...out, ...process.env };
}

const env = loadEnv();
const log = (...a) => console.log('[emails]', ...a);

/**
 * Where the masthead logo is fetched from.
 *
 * A public bucket, because an email client fetches it with no session. Derived
 * from SUPABASE_URL so a project change does not silently leave every email
 * pointing at the old one.
 */
const logoUrl = () =>
  process.env.SPD_EMAIL_LOGO_URL ??
  `${env.SUPABASE_URL}/storage/v1/object/public/email-assets/logo.png`;

async function render(template) {
  const layout = await readFile(resolve(BACKEND, 'emails/layout.html'), 'utf8');
  return layout
    .replace('{{SUBJECT}}', template.subject)
    .replace('{{PREHEADER}}', template.preheader)
    .replace('{{LOGO_URL}}', logoUrl())
    .replace('{{CONTENT}}', template.html.trim())
    .replace('{{FOOTER_NOTE}}', template.footer);
}

async function build() {
  await mkdir(DIST, { recursive: true });
  for (const [name, template] of Object.entries(templates)) {
    await writeFile(resolve(DIST, `${name}.html`), await render(template), 'utf8');
    await writeFile(resolve(DIST, `${name}.txt`), template.text.trim(), 'utf8');
  }
  log(`rendered ${Object.keys(templates).length} templates into emails/dist`);
}

/**
 * One page containing every template, so the whole set can be reviewed at once
 * rather than opening a dozen files. Each is framed in an iframe so one
 * template's styles cannot bleed into the next.
 */
async function preview() {
  await build();
  const names = Object.keys(templates);
  const page = `<!doctype html>
<meta charset="utf-8">
<title>Starpoint Discard email templates</title>
<style>
  body { margin:0; padding:32px; background:#0a0a0a; color:#eee;
         font:14px/1.5 Inter,system-ui,sans-serif; }
  h1 { font-size:20px; margin:0 0 4px; }
  p.note { color:#9a9a9a; margin:0 0 28px; }
  .grid { display:flex; flex-wrap:wrap; gap:28px; align-items:flex-start; }
  figure { margin:0; }
  figcaption { font-weight:600; margin-bottom:8px; }
  figcaption span { display:block; font-weight:400; font-size:12px; color:#8a8a8a; }
  iframe { width:620px; height:760px; border:0; border-radius:12px; background:#111; }
</style>
<h1>Email templates</h1>
<p class="note">
  Rendered locally. The animated masthead plays in Apple Mail and iOS Mail;
  Gmail and Outlook strip the keyframes and show the solid brand background,
  which is the intended fallback.
</p>
<div class="grid">
${names
  .map(
    (name) => `  <figure>
    <figcaption>${name}<span>${templates[name].subject}</span></figcaption>
    <iframe src="./dist/${name}.html" title="${name}"></iframe>
  </figure>`,
  )
  .join('\n')}
</div>
`;
  await writeFile(resolve(BACKEND, 'emails/preview.html'), page, 'utf8');
  log('wrote emails/preview.html');
}

async function upload() {
  const ref = env.SUPABASE_PROJECT_REF;
  const token = env.SUPABASE_ACCESS_TOKEN;
  if (!ref || !token) {
    throw new Error('SUPABASE_PROJECT_REF and SUPABASE_ACCESS_TOKEN must be set.');
  }

  // One PATCH carrying every template. Sending them one at a time would leave
  // the project half updated if a later call failed.
  //
  // Content and subject live under different key shapes: the body is
  // `mailer_templates_<type>_content` while the subject is
  // `mailer_subjects_<type>`. Guessing a symmetric name silently does nothing,
  // since the API accepts unknown keys and drops them.
  const body = {};
  for (const template of AUTH_TEMPLATES) {
    body[`${template.supabaseType}_content`] = await render(template);
    body[template.supabaseType.replace('mailer_templates_', 'mailer_subjects_')] =
      template.subject;
  }

  // Supabase ships the security notifications disabled. "Your password was
  // changed" is often the only warning a user gets that their account was taken
  // over, so they are turned on here rather than left to a dashboard toggle
  // nobody remembers.
  body.mailer_notifications_password_changed_enabled = true;
  body.mailer_notifications_email_changed_enabled = true;

  const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/config/auth`, {
    method: 'PATCH',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });

  if (!res.ok) {
    throw new Error(`upload failed (${res.status}): ${(await res.text()).slice(0, 400)}`);
  }
  log(`uploaded ${AUTH_TEMPLATES.length} auth templates to ${ref}`);
  for (const t of AUTH_TEMPLATES) log(`  ${t.name}: ${t.subject}`);
}

const commands = { build, upload, preview };
const command = process.argv[2] ?? 'build';

if (!commands[command]) {
  console.error(`Unknown command "${command}". Use: ${Object.keys(commands).join(', ')}`);
  process.exit(1);
}

commands[command]().catch((error) => {
  console.error(`[emails] ${error.message}`);
  process.exit(1);
});

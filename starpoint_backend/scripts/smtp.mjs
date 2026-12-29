#!/usr/bin/env node
/**
 * Reads and sets the project's outbound mail configuration.
 *
 *   node scripts/smtp.mjs show            what the project is sending through
 *   node scripts/smtp.mjs apply           write SMTP_* from .env to the project
 *   node scripts/smtp.mjs probe <email>   send a real code and time the call
 *
 * ## Why this script exists
 *
 * Sign up codes were arriving late or not at all, and someone had to retry
 * several times to receive one. The project was relaying auth mail through
 * Gmail, from a personal gmail.com address, with an app password:
 *
 *     smtp_host  = smtp.gmail.com
 *     smtp_user  = <a personal gmail account>
 *
 * That is not a transactional mail path, and it fails in exactly the way that
 * was reported rather than in an obvious one:
 *
 *  - **It is a first contact message from an unknown personal address** that
 *    contains a six digit code and a link. For a recipient who has never
 *    corresponded with that account, that is close to the definition of what a
 *    spam filter is looking for. The usual outcome is the spam folder or a
 *    delayed delivery, not a rejection.
 *  - **Google throttles app password SMTP from datacentre addresses.** Supabase
 *    sends from its own hosts, so Google sees a personal account relaying from
 *    an address it does not associate with that person and defers with a 4xx.
 *    A deferral is a later delivery, not an error.
 *  - **Gmail's send limits are daily and shared with the human's own mail.**
 *    Once hit, every code stops going out, and nothing in the app can tell.
 *  - **There is no delivery record at all.** No bounce handling, no suppression
 *    list, no log of whether a given code was accepted. When somebody says they
 *    did not get it there is nothing to check.
 *
 * The part that makes this hard to notice: when Gmail accepts and then queues,
 * Supabase's send call **succeeds**. The app is told the code was sent, the
 * person is told to check their email, and the message is sitting in a queue.
 * No error appears anywhere, which is why this looked intermittent rather than
 * broken.
 *
 * ## The fix this script applies
 *
 * A transactional provider sending from the service's own domain. Any of
 * Resend, Postmark, Brevo, SendGrid or Mailgun does the job; the choice barely
 * matters next to the two things that do:
 *
 *  1. The envelope and From are on a domain the project controls, with SPF and
 *     DKIM published for it, so the mail authenticates as itself.
 *  2. The provider is built for this, so there are delivery logs, bounce
 *     webhooks and a per-month allowance that is not shared with anyone's
 *     personal inbox.
 *
 * The DNS records are the provider's to give and the operator's to publish:
 * this script cannot do that part, and `apply` will not pretend the switch is
 * finished until it has been done. What it does is make the change itself one
 * reviewable command rather than a dashboard visit nobody can diff.
 */
import { readFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import process from 'node:process';

// Resolved the way the other scripts do it. A URL pathname is percent encoded
// and carries a leading slash on Windows, which turns into `C:\C:\...`.
const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const API = 'https://api.supabase.com/v1';

/** Reads the repo root `.env` the same way the other scripts do. */
async function loadEnv() {
  const text = await readFile(resolve(ROOT, '..', '.env'), 'utf8');
  const env = {};
  for (const line of text.split(/\r?\n/)) {
    const match = /^\s*([A-Z0-9_]+)\s*=\s*(.*)$/.exec(line);
    if (match) env[match[1]] = match[2].trim().replace(/^["']|["']$/g, '');
  }
  return env;
}

const env = await loadEnv();
const TOKEN = env.SUPABASE_ACCESS_TOKEN;
const REF = env.SUPABASE_PROJECT_REF;
const log = (...a) => console.log('[smtp]', ...a);

function requireManagementAccess() {
  if (!TOKEN || !REF) {
    throw new Error(
      'SUPABASE_ACCESS_TOKEN and SUPABASE_PROJECT_REF must be set in .env',
    );
  }
}

async function authConfig() {
  const response = await fetch(`${API}/projects/${REF}/config/auth`, {
    headers: { Authorization: `Bearer ${TOKEN}` },
    signal: AbortSignal.timeout(60_000),
  });
  if (!response.ok) {
    throw new Error(`reading auth config: ${response.status} ${await response.text()}`);
  }
  return response.json();
}

/** Hosts that are a personal mailbox rather than a transactional relay. */
const CONSUMER_HOSTS = [
  'smtp.gmail.com',
  'smtp.mail.yahoo.com',
  'smtp-mail.outlook.com',
  'smtp.office365.com',
  'smtp.live.com',
  'smtp.zoho.com',
];

function verdict(config) {
  const host = (config.smtp_host ?? '').toLowerCase();
  const from = config.smtp_admin_email ?? '';
  const problems = [];

  if (!host) {
    problems.push(
      'No SMTP host is set, so the project is on Supabase\'s built in mail ' +
        'service. That is shared, heavily rate limited and documented as not ' +
        'for production.',
    );
  } else if (CONSUMER_HOSTS.includes(host)) {
    problems.push(
      `${host} is a personal mailbox, not a transactional relay. It throttles ` +
        'sends from datacentre addresses, its daily limit is shared with the ' +
        'account owner\'s own mail, and it keeps no delivery record.',
    );
  }

  const domain = from.split('@')[1]?.toLowerCase() ?? '';
  if (domain && ['gmail.com', 'yahoo.com', 'outlook.com', 'hotmail.com'].includes(domain)) {
    problems.push(
      `Mail is sent as ${from}. A first contact message from a personal ` +
        'address carrying a code and a link is what a spam filter is built to ' +
        'catch, which is why a code arrives late rather than never.',
    );
  }

  return problems;
}

async function show() {
  requireManagementAccess();
  const config = await authConfig();

  const rows = {
    host: config.smtp_host || '(Supabase built in service)',
    port: config.smtp_port ?? '',
    user: config.smtp_user ?? '',
    'from address': config.smtp_admin_email ?? '',
    'sender name': config.smtp_sender_name ?? '',
    password: config.smtp_pass ? 'set' : 'not set',
    'min seconds between sends': config.smtp_max_frequency ?? '',
    'emails per hour': config.rate_limit_email_sent ?? '',
    'code length': config.mailer_otp_length ?? '',
    'code lifetime': `${config.mailer_otp_exp ?? '?'}s`,
    'confirmation required': config.mailer_autoconfirm === false,
  };
  for (const [name, value] of Object.entries(rows)) {
    log(`${name.padEnd(26)} ${value}`);
  }

  const problems = verdict(config);
  if (problems.length === 0) {
    log('');
    log('This looks like a transactional sender.');
    return;
  }
  console.log('');
  for (const problem of problems) log(`PROBLEM  ${problem}`);
  console.log('');
  log('Set SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS and SMTP_FROM in .env,');
  log('then run: npm run smtp:apply');
}

async function apply() {
  requireManagementAccess();

  const required = ['SMTP_HOST', 'SMTP_PORT', 'SMTP_USER', 'SMTP_PASS', 'SMTP_FROM'];
  const missing = required.filter((name) => !env[name]);
  if (missing.length > 0) {
    throw new Error(
      `missing in .env: ${missing.join(', ')}\n\n` +
        'Example, for a provider sending from the service\'s own domain:\n' +
        '  SMTP_HOST=smtp.resend.com\n' +
        '  SMTP_PORT=587\n' +
        '  SMTP_USER=resend\n' +
        '  SMTP_PASS=<the provider API key>\n' +
        '  SMTP_FROM=no-reply@starpointdiscard.com\n' +
        '  SMTP_SENDER_NAME=Starpoint Discard\n',
    );
  }

  const from = env.SMTP_FROM;
  const domain = from.split('@')[1]?.toLowerCase() ?? '';
  if (['gmail.com', 'yahoo.com', 'outlook.com', 'hotmail.com'].includes(domain)) {
    throw new Error(
      `SMTP_FROM is ${from}, which is a personal mailbox domain. Sending ` +
        'service mail from one is the problem this script exists to fix, so ' +
        'it is refused here rather than applied and discovered later. Use an ' +
        'address on a domain the project controls.',
    );
  }

  const body = {
    smtp_host: env.SMTP_HOST,
    smtp_port: String(env.SMTP_PORT),
    smtp_user: env.SMTP_USER,
    smtp_pass: env.SMTP_PASS,
    smtp_admin_email: from,
    smtp_sender_name: env.SMTP_SENDER_NAME ?? 'Starpoint Discard',
    // One second between sends. The default on some projects is 60, which
    // turns a legitimate second attempt into a silent refusal.
    smtp_max_frequency: Number(env.SMTP_MAX_FREQUENCY ?? 1),
  };

  const response = await fetch(`${API}/projects/${REF}/config/auth`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(60_000),
  });
  if (!response.ok) {
    throw new Error(`applying SMTP config: ${response.status} ${await response.text()}`);
  }

  log(`now sending through ${body.smtp_host} as ${from}`);
  console.log('');
  log('Not finished yet. Two things remain, and neither can be done here:');
  log(`  1. Verify ${domain} with the provider and publish the SPF and DKIM`);
  log('     records it gives you. Without them the mail is unauthenticated,');
  log('     which is the same spam folder by a different route.');
  log('  2. Send a real code to an address on another provider and confirm it');
  log('     arrives in the inbox: npm run smtp:probe -- someone@example.com');
}

/**
 * Sends a real code and reports what the API said.
 *
 * Worth being exact about what this proves. A success here means the relay
 * accepted the message, which is the step that was never failing: Gmail
 * accepted and then queued. It cannot tell you the message was delivered, or
 * which folder it landed in. For that, read the provider's delivery log and
 * look in the inbox.
 */
async function probe(email) {
  if (!email) throw new Error('usage: node scripts/smtp.mjs probe <email>');
  const url = env.SUPABASE_URL;
  const anon = env.SUPABASE_ANON_KEY ?? env.SUPABASE_PUBLISHABLE_KEY;
  if (!url || !anon) throw new Error('SUPABASE_URL and SUPABASE_ANON_KEY must be set');

  log(`asking the project to send a sign in code to ${email}`);
  const started = Date.now();
  const response = await fetch(`${url}/auth/v1/otp`, {
    method: 'POST',
    headers: { apikey: anon, 'Content-Type': 'application/json' },
    // No user is created: this only sends if the address already has an
    // account, so a probe cannot leave a half made account behind.
    body: JSON.stringify({ email, create_user: false }),
    signal: AbortSignal.timeout(90_000),
  });
  const elapsed = Date.now() - started;
  const text = await response.text();

  log(`HTTP ${response.status} in ${elapsed}ms`);
  if (text) log(text.slice(0, 500));

  if (!response.ok) {
    log('');
    log('The relay refused the message outright, which is the easy case: the');
    log('host, credentials or sender address are wrong. Fix those first.');
    return;
  }

  console.log('');
  log('Accepted by the relay. That is all this can tell you, and it is less');
  log('than it sounds: a queued message is also an accepted one, which is how');
  log('the original problem hid. Now check the inbox, check spam, and read the');
  log('provider\'s delivery log for this address.');
  if (elapsed > 5000) {
    log('');
    log(`${elapsed}ms is slow for an accept. A relay that takes this long to`);
    log('take the message is usually throttling the sender.');
  }
}

const [command, ...rest] = process.argv.slice(2);
try {
  switch (command) {
    case 'show':
      await show();
      break;
    case 'apply':
      await apply();
      break;
    case 'probe':
      await probe(rest[0]);
      break;
    default:
      console.log(
        'usage: node scripts/smtp.mjs show | apply | probe <email>',
      );
      process.exitCode = 1;
  }
} catch (error) {
  console.error(`[smtp] ${error.message}`);
  process.exitCode = 1;
}

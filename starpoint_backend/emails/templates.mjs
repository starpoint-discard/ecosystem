/**
 * Email content, one entry per message the service sends.
 *
 * Only the inner body lives here; `layout.html` supplies the shell. Every
 * template is written twice, as HTML and as plain text, because a text part is
 * not a courtesy: without it, spam filters score the message worse and clients
 * that refuse HTML show nothing at all.
 *
 * Supabase auth templates interpolate Go variables, so `{{ .Token }}` and
 * friends pass through untouched. The transactional templates use `{{name}}`
 * placeholders that the sending Edge Function fills.
 */

/** Big, selectable one time code. The single most copied thing in any inbox. */
const code = (value) => `
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"
    style="margin:28px 0;">
    <tr>
      <td class="spd-code" align="center"
        style="background:#111111; border-radius:14px; padding:24px 16px;
          font-family:'Courier New',Courier,monospace; font-size:38px; font-weight:700;
          letter-spacing:12px; color:#ffffff;">
        ${value}
      </td>
    </tr>
  </table>`;

/**
 * Bulletproof-ish button.
 *
 * Outlook ignores border-radius and padding on an anchor, so the shape comes
 * from the surrounding table cell and the anchor carries the click target.
 */
const button = (label, href) => `
  <table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:28px 0;">
    <tr>
      <td align="center" bgcolor="#ffffff" style="border-radius:14px;">
        <a href="${href}"
          style="display:inline-block; padding:16px 34px; font-family:Helvetica,Arial,sans-serif;
            font-size:16px; font-weight:700; color:#111111; border-radius:14px;">
          ${label}
        </a>
      </td>
    </tr>
  </table>`;

const heading = (text) => `
  <h1 class="spd-h1 spd-text"
    style="margin:0 0 14px 0; font-family:'Poppins',Helvetica,Arial,sans-serif;
      font-size:28px; line-height:36px; font-weight:700; color:#ffffff;">
    ${text}
  </h1>`;

const paragraph = (text) => `
  <p class="spd-text"
    style="margin:0 0 16px 0; font-family:Helvetica,Arial,sans-serif; font-size:16px;
      line-height:26px; color:#e4e4e7;">
    ${text}
  </p>`;

const muted = (text) => `
  <p class="spd-muted"
    style="margin:0 0 16px 0; font-family:Helvetica,Arial,sans-serif; font-size:14px;
      line-height:22px; color:#a1a1aa;">
    ${text}
  </p>`;

/** Key and value rows, for receipts and confirmations. */
const details = (rows) => `
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"
    style="margin:8px 0 24px 0; background:#111111; border-radius:14px;">
    ${rows
      .map(
        ([key, value], index) => `
    <tr>
      <td class="spd-muted" style="padding:${index === 0 ? '18px' : '10px'} 20px 10px 20px;
        font-family:Helvetica,Arial,sans-serif; font-size:14px; color:#8a8a8a;">${key}</td>
      <td class="spd-text" align="right" style="padding:${index === 0 ? '18px' : '10px'} 20px 10px 20px;
        font-family:Helvetica,Arial,sans-serif; font-size:14px; font-weight:600;
        color:#ffffff;">${value}</td>
    </tr>`,
      )
      .join('')}
    <tr><td colspan="2" style="padding-bottom:10px;"></td></tr>
  </table>`;

/** A short reassurance line, used where a message could alarm someone. */
const reassure = (text) => `
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"
    style="margin:4px 0 8px 0;">
    <tr>
      <td style="border-left:3px solid #4ade80; padding:2px 0 2px 14px;">
        <p class="spd-muted" style="margin:0; font-family:Helvetica,Arial,sans-serif;
          font-size:14px; line-height:22px; color:#a1a1aa;">${text}</p>
      </td>
    </tr>
  </table>`;

const IGNORE = 'If you did not request this, you can ignore this email and nothing will change.';

export const templates = {
  // ---------------------------------------------------------------------------
  // Supabase auth templates. Variables are Go syntax and pass through as is.
  // ---------------------------------------------------------------------------

  confirmation: {
    supabaseType: 'mailer_templates_confirmation',
    subject: 'Your Starpoint Discard code is {{ .Token }}',
    preheader: 'Confirm your email to finish setting up your account.',
    footer: IGNORE,
    html: `
      ${heading('Confirm your email')}
      ${paragraph('Welcome to Starpoint Discard. Enter this code in the app to finish setting up your account.')}
      ${code('{{ .Token }}')}
      ${muted('This code expires in 15 minutes and can only be used once.')}
      ${reassure('We will never ask you for this code by phone or message. Anyone who does is not us.')}`,
    text: `Confirm your email

Welcome to Starpoint Discard. Enter this code in the app to finish setting up your account.

{{ .Token }}

This code expires in 15 minutes and can only be used once.
We will never ask you for this code by phone or message.

${IGNORE}`,
  },

  recovery: {
    supabaseType: 'mailer_templates_recovery',
    subject: 'Reset your Starpoint Discard password',
    preheader: 'Use this code to set a new password.',
    footer: 'If you did not ask to reset your password, ignore this email. Your password stays as it is.',
    html: `
      ${heading('Reset your password')}
      ${paragraph('Enter this code in the app, then choose a new password.')}
      ${code('{{ .Token }}')}
      ${muted('This code expires in 15 minutes.')}
      ${reassure('Your current password keeps working until you set a new one.')}`,
    text: `Reset your password

Enter this code in the app, then choose a new password.

{{ .Token }}

This code expires in 15 minutes. Your current password keeps working until you set a new one.

If you did not ask to reset your password, ignore this email.`,
  },

  magic_link: {
    supabaseType: 'mailer_templates_magic_link',
    subject: 'Your Starpoint Discard sign in link',
    preheader: 'Sign in without a password.',
    footer: IGNORE,
    html: `
      ${heading('Sign in to Starpoint Discard')}
      ${paragraph('Tap the button below to sign in. The link works once and expires in 15 minutes.')}
      ${button('Sign in', '{{ .ConfirmationURL }}')}
      ${muted('If the button does not work, copy this link into your browser:<br /><span style="color:#60a5fa; word-break:break-all;">{{ .ConfirmationURL }}</span>')}`,
    text: `Sign in to Starpoint Discard

Open this link to sign in. It works once and expires in 15 minutes.

{{ .ConfirmationURL }}

${IGNORE}`,
  },

  email_change: {
    supabaseType: 'mailer_templates_email_change',
    subject: 'Confirm your new email address',
    preheader: 'Confirm the change to your Starpoint Discard account.',
    footer: 'If you did not ask to change your email, contact us immediately by replying to this message.',
    html: `
      ${heading('Confirm your new email')}
      ${paragraph('You asked to change the email on your account from {{ .Email }} to {{ .NewEmail }}.')}
      ${code('{{ .Token }}')}
      ${muted('Until you confirm, your account keeps using its current address.')}`,
    text: `Confirm your new email

You asked to change the email on your account from {{ .Email }} to {{ .NewEmail }}.

{{ .Token }}

Until you confirm, your account keeps using its current address.

If you did not ask for this, contact us immediately by replying.`,
  },

  invite: {
    supabaseType: 'mailer_templates_invite',
    subject: 'You have been invited to Starpoint Discard',
    preheader: 'Set up your account to get started.',
    footer: 'If this invitation was not meant for you, you can ignore it.',
    html: `
      ${heading('You have been invited')}
      ${paragraph('Someone at Starpoint Discard invited you to join. Tap below to set up your account.')}
      ${button('Accept invitation', '{{ .ConfirmationURL }}')}
      ${muted('If the button does not work, copy this link into your browser:<br /><span style="color:#60a5fa; word-break:break-all;">{{ .ConfirmationURL }}</span>')}`,
    text: `You have been invited to Starpoint Discard

Open this link to set up your account:

{{ .ConfirmationURL }}

If this invitation was not meant for you, ignore it.`,
  },

  reauthentication: {
    supabaseType: 'mailer_templates_reauthentication',
    subject: 'Confirm it is you',
    preheader: 'Enter this code to continue.',
    footer: 'If you did not trigger this, change your password immediately.',
    html: `
      ${heading('Confirm it is you')}
      ${paragraph('Enter this code to continue with the action you started.')}
      ${code('{{ .Token }}')}
      ${muted('This code expires in 15 minutes.')}`,
    text: `Confirm it is you

Enter this code to continue with the action you started.

{{ .Token }}

This code expires in 15 minutes.

If you did not trigger this, change your password immediately.`,
  },

  password_changed: {
    supabaseType: 'mailer_templates_password_changed_notification',
    subject: 'Your Starpoint Discard password was changed',
    preheader: 'If this was not you, act now.',
    footer: 'You are receiving this because security notifications are always on.',
    html: `
      ${heading('Your password was changed')}
      ${paragraph('The password on your Starpoint Discard account was just changed.')}
      ${reassure('If you made this change, there is nothing to do.')}
      ${paragraph('<strong>If this was not you</strong>, someone else may have access. Reset your password immediately and reply to this email so we can help.')}`,
    text: `Your password was changed

The password on your Starpoint Discard account was just changed.

If you made this change, there is nothing to do.

If this was NOT you, someone else may have access. Reset your password
immediately and reply to this email so we can help.`,
  },

  email_changed: {
    supabaseType: 'mailer_templates_email_changed_notification',
    subject: 'The email on your account was changed',
    preheader: 'If this was not you, act now.',
    footer: 'You are receiving this because security notifications are always on.',
    html: `
      ${heading('Your email address was changed')}
      ${paragraph('The address on your Starpoint Discard account was changed to {{ .NewEmail }}.')}
      ${paragraph('<strong>If this was not you</strong>, reply to this email immediately. This message was sent to your old address so that you would see it.')}`,
    text: `Your email address was changed

The address on your Starpoint Discard account was changed to {{ .NewEmail }}.

If this was NOT you, reply to this email immediately. This message was sent to
your old address so that you would see it.`,
  },

  // ---------------------------------------------------------------------------
  // Transactional templates, sent by the app rather than by Supabase auth.
  // Placeholders are {{name}} and are filled by the sending Edge Function.
  // ---------------------------------------------------------------------------

  pickup_booked: {
    subject: 'Pickup {{reference}} is booked',
    preheader: 'We have your collection booked for {{scheduled}}.',
    footer: 'Manage or cancel this pickup any time in the app.',
    html: `
      ${heading('Your pickup is booked')}
      ${paragraph('Thanks {{name}}. A rider will collect your waste at the time below.')}
      ${details([
        ['Reference', '{{reference}}'],
        ['Waste type', '{{wasteType}}'],
        ['Bin size', '{{binSize}}'],
        ['When', '{{scheduled}}'],
        ['Where', '{{address}}'],
        ['Total', '{{total}}'],
      ])}
      ${reassure('You can follow your rider on the map once the job is accepted.')}`,
    text: `Your pickup is booked

Thanks {{name}}. A rider will collect your waste at the time below.

Reference: {{reference}}
Waste type: {{wasteType}}
Bin size:   {{binSize}}
When:       {{scheduled}}
Where:      {{address}}
Total:      {{total}}

Follow your rider on the map in the app once the job is accepted.`,
  },

  pickup_completed: {
    subject: 'Pickup {{reference}} is complete',
    preheader: 'Thanks for keeping Ghana clean.',
    footer: 'Rate your rider in the app to help us keep standards up.',
    html: `
      ${heading('Collected. Thank you.')}
      ${paragraph('{{rider}} has completed your pickup.')}
      ${details([
        ['Reference', '{{reference}}'],
        ['Completed', '{{completed}}'],
        ['Paid with', '{{paymentMethod}}'],
        ['Total', '{{total}}'],
      ])}
      ${muted('This is your receipt. Keep it for your records.')}`,
    text: `Collected. Thank you.

{{rider}} has completed your pickup.

Reference: {{reference}}
Completed: {{completed}}
Paid with: {{paymentMethod}}
Total:     {{total}}

This is your receipt. Keep it for your records.`,
  },

  payment_receipt: {
    subject: 'Payment received: {{amount}}',
    preheader: 'We received your payment. Reference {{reference}}.',
    footer: 'This is an automatic receipt. No action is needed.',
    html: `
      ${heading('Payment received')}
      ${paragraph('Thanks {{name}}, your payment went through.')}
      ${details([
        ['Amount', '{{amount}}'],
        ['Reference', '{{reference}}'],
        ['Method', '{{method}}'],
        ['Paid at', '{{paidAt}}'],
      ])}
      ${reassure('We never store your full mobile money number, and we never ask for your PIN.')}`,
    text: `Payment received

Thanks {{name}}, your payment went through.

Amount:    {{amount}}
Reference: {{reference}}
Method:    {{method}}
Paid at:   {{paidAt}}

We never store your full mobile money number, and we never ask for your PIN.`,
  },

  payment_failed: {
    subject: 'Your payment did not go through',
    preheader: 'Nothing was charged. You can try again in the app.',
    footer: 'Your pickup is still booked. It just has not been paid for yet.',
    html: `
      ${heading('Payment did not go through')}
      ${paragraph('We could not take payment for {{reference}}. Nothing has been charged.')}
      ${details([
        ['Amount', '{{amount}}'],
        ['Reason', '{{reason}}'],
      ])}
      ${paragraph('Open the app to try again, or choose cash on pickup instead.')}`,
    text: `Payment did not go through

We could not take payment for {{reference}}. Nothing has been charged.

Amount: {{amount}}
Reason: {{reason}}

Open the app to try again, or choose cash on pickup instead.`,
  },

  subscription_active: {
    subject: 'Your {{plan}} subscription is active',
    preheader: 'Your plan is live until {{renews}}.',
    footer: 'Cancel any time in the app. You keep the period you have paid for.',
    html: `
      ${heading('Your subscription is active')}
      ${paragraph('Thanks {{name}}. Your {{plan}} plan is live.')}
      ${details([
        ['Plan', '{{plan}}'],
        ['Included', '{{allowance}}'],
        ['Price', '{{price}}'],
        ['Renews', '{{renews}}'],
      ])}
      ${reassure('Your collections are now covered. Book them as normal in the app.')}`,
    text: `Your subscription is active

Thanks {{name}}. Your {{plan}} plan is live.

Plan:     {{plan}}
Included: {{allowance}}
Price:    {{price}}
Renews:   {{renews}}

Cancel any time in the app. You keep the period you have paid for.`,
  },

  rider_approved: {
    subject: 'You are approved to ride',
    preheader: 'Go online and start accepting pickups.',
    footer: 'Questions about your account? Reply to this email.',
    html: `
      ${heading('You are approved')}
      ${paragraph('Welcome aboard {{name}}. Your rider account has been approved.')}
      ${paragraph('Open the rider app, go online, and jobs near you will appear straight away.')}
      ${reassure('Earnings are shown after each completed job and can be withdrawn to mobile money.')}`,
    text: `You are approved

Welcome aboard {{name}}. Your rider account has been approved.

Open the rider app, go online, and jobs near you will appear straight away.
Earnings are shown after each completed job and can be withdrawn to mobile money.`,
  },

  issue_resolved: {
    subject: 'Update on your report {{reference}}',
    preheader: 'We have looked into it.',
    footer: 'If this is not resolved for you, reply and we will pick it back up.',
    html: `
      ${heading('We have looked into it')}
      ${paragraph('Thanks for reporting this. Here is what we did.')}
      ${details([
        ['Reference', '{{reference}}'],
        ['Reported', '{{reported}}'],
      ])}
      ${paragraph('{{resolution}}')}`,
    text: `We have looked into it

Thanks for reporting this. Here is what we did.

Reference: {{reference}}
Reported:  {{reported}}

{{resolution}}

If this is not resolved for you, reply and we will pick it back up.`,
  },

  event_quote: {
    subject: 'Your event plan quote: {{quote}}',
    preheader: 'Here is what your event collection will cost.',
    footer: 'Confirm in the app to lock in this date.',
    html: `
      ${heading('Your event quote')}
      ${paragraph('Thanks {{name}}. Here is our quote for {{eventType}}.')}
      ${details([
        ['Reference', '{{reference}}'],
        ['Event', '{{eventType}}'],
        ['Starts', '{{starts}}'],
        ['Location', '{{location}}'],
        ['Quote', '{{quote}}'],
      ])}
      ${paragraph('Confirm in the app and we will schedule the crew.')}`,
    text: `Your event quote

Thanks {{name}}. Here is our quote for {{eventType}}.

Reference: {{reference}}
Event:     {{eventType}}
Starts:    {{starts}}
Location:  {{location}}
Quote:     {{quote}}

Confirm in the app and we will schedule the crew.`,
  },
};

export const AUTH_TEMPLATES = Object.entries(templates)
  .filter(([, t]) => t.supabaseType)
  .map(([name, t]) => ({ name, ...t }));

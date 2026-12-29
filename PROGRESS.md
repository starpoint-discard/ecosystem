# Starpoint Discard: build progress

"Your Smart Waste Disposal" - an on-demand paid waste collection service in Ghana.
Four systems: user app (Flutter), rider app (Flutter), admin (Next.js), backend (Supabase).

Plan of record: `.claude/plans/meticulously-go-through-it-binary-hummingbird.md`.

## Status

| Slice | Scope | State |
|-------|-------|-------|
| 0 | Figma pull, design tokens, scaffolding | **done and verified** |
| 1 | Schema, RLS, storage, navigation | **done and verified** |
| 2 | Auth end to end | **done and verified** |
| 3 | Request pickup + rider claim | **done and verified** |
| 4 | Fulfilment, tracking, completion | **done and verified** |
| 5 | Payments, subscriptions, event plans | **done and verified** |
| 6 | Support and content | **done and verified** |
| 7 | Admin operations | **done and verified** |
| 8 | Hardening and release | **done and verified** |

---

## Slice 0

### Done

**Repo foundation.** `git init`, root `.gitignore`, `.env.example` and a gitignored
`.env`. Backend relocated to `starpoint_backend/` per instruction.

**Figma sync pipeline** (`tools/figma-sync`, zero runtime dependencies):

| Command | Result |
|---------|--------|
| `pull` | caches the 3.6 MB / 4263 node file to `design/.cache/file.json` |
| `tokens` | derives `design/tokens.json` by frequency analysis |
| `screens` | writes 152 screen specs to `design/screens/*.json` plus an index |
| `assets` | downloads 94/94 images, identifies 26 Material Symbols |
| `generate` | emits `tokens.g.dart` and `tokens.css`, runs the contrast gate |
| `preview` | rebuilds every screen as local HTML in `design/preview/` |

Run everything with `npm run all` from `tools/figma-sync`.

### What the designs actually contain

- **84 user screens, 68 rider screens.** All 360x800.
- **The app is dark themed.** 126 of 134 screens sit on `#111111` or `#3d3d3d`, with
  `#ffffff` text. My initial read of it as a light app was wrong; the token extractor
  established this from the real distribution of top-level frame fills.
- **No design system in the file.** 0 published styles, 0 published components. Tokens
  had to be recovered from raw node usage rather than read from Figma.
- **Iconography is Google Material Symbols**, dropped in as frames named like
  `arrow_back_ios_24dp_5F6368_FILL1_wght400_GRAD0_opsz24`. 26 distinct symbols. Parsing
  those names means both apps can render the icon font instead of shipping SVGs. There
  is no bespoke vector art in the file at all, confirmed by scanning every named
  container holding vector geometry.
- **Imagery is 94 raster fills**, all downloaded to `design/assets/images/`.

### Derived tokens

Background `#111111`, surface `#3d3d3d`, text `#ffffff` / `#d9d9d9` / `#aeaaaa`.
Waste-type accents read off the Waste Types screen by swatch position, not guessed:
household `#d5e7f7`, bulky `#f0d5f7`, industrial `#f7f6d5`, agricultural `#d5f7d5`.
Type ramp is 13 roles built from the most-used styles (Inter, plus Poppins 14/700 for
labels). Status colours are not in the file and were chosen to clear 4.5:1 on the dark
background. All four contrast checks pass.

### Scaffolding, verified

**Open source only.** No proprietary or keyed service is used anywhere in the stack:

| Need | Choice | Licence and cost |
|------|--------|------------------|
| Map rendering | `flutter_map` (Leaflet port) | BSD-3, free |
| Map tiles | OpenFreeMap | free at any volume, no key, self-hostable |
| Geocoding | Nominatim (OpenStreetMap) | free, attribution and user agent required |
| Routing and turn by turn | OSRM (FOSSGIS instance) | BSD-2, free, self-hostable |
| Device location | `geolocator` | MIT |
| Icons | Material Symbols font | Apache-2.0 |
| Fonts | Inter and Poppins, bundled | SIL OFL |
| Notifications | `flutter_local_notifications` + Supabase Realtime | BSD-3 |
| Error tracking (Slice 8) | GlitchTip, Sentry compatible | self-hostable |

Nominatim and OSRM both need an identifying user agent, so `GeoService` sends one
and throttles itself to their stated request rates.

**Each app is fully standalone.** There is no shared package. Every app carries its
own copy of the foundation under `lib/core/`: design system (`SpdTheme`, `SpdMotion`,
`SpdFadeIn`), generated tokens and assets, `Result` and `Failure`, Supabase bootstrap
with full Postgres and auth error mapping, the geo stack (`GeoService`, distance,
bearing, Ghana Post digital address validation, polyline decoding), and the shared UI
primitives. Each app also has its own fonts, artwork, `env.json` and README, and
references no sibling folder, so a directory can be copied out on its own and still
build, test and release.

Duplication is bounded rather than open ended: `tools/figma-sync` writes
`tokens.g.dart` and `assets.g.dart` into **both** apps, so the entire design layer is
generated and cannot drift. Only the hand written core files are genuinely duplicated.

**Both Flutter apps.** Feature-based clean architecture skeleton, Riverpod, go_router,
and a design system page that doubles as a living style guide and as the Slice 0
proof that tokens, bundled fonts, Material Symbols and motion all resolve on device.

| Check | Result |
|-------|--------|
| `flutter analyze` on both apps | no issues |
| user app tests | 35 passed |
| rider app tests | 35 passed |
| cross-app or shared-package references | none |
| user app debug APK | built |
| rider app debug APK | built |
| user app release APK, minified and shrunk | built, 50.4 MB universal |

Android needed three fixes to build: core library desugaring for
`flutter_local_notifications`, a `minSdk` floor of 23, and proguard keep rules. The
release APK is a universal build carrying every ABI; Slice 8 switches releases to an
app bundle, which cuts the delivered size to roughly a third.

Run either app with `flutter run --dart-define-from-file=../env.json`. `env.json` is
gitignored; `env.example.json` is the template.

### Known limits, carried forward

1. **Figma render endpoint is exhausted.** The account is on the `starter` tier and the
   image endpoint returned `Retry-After: 399230s` (about 4.6 days). Reference PNGs of
   each screen cannot be exported until then. This does not block the build: the screen
   specs carry exact geometry, fills, radii, effects and text, and `npm run preview`
   reconstructs every screen locally as HTML for visual checking. `assets` now skips
   this step with a clear message instead of failing the run.
2. **The admin has no Figma design.** The third canvas is a single empty frame. The
   admin will be derived from the same tokens so it reads as one family.
3. **Parts of the rider app are placeholder.** "Available Pickups" is Lorem ipsum, and
   "Job List" plus one "Home" frame carry only a title. Every screen extrapolated rather
   than copied will be listed here as it is built.
4. **Spacing is not recoverable from Figma.** The file uses absolute positioning with no
   auto-layout, so no spacing values exist to extract. A 4pt scale is used instead and
   `$meta.spacingSource` records that.
5. **A brand font "Americans Classy"** appears once at 60px on splash artwork. It is not
   a Google Font. That artwork is already covered by the exported raster assets, so no
   font licensing is needed.

### Action required from you

Rotate these, all shared in plaintext: Supabase `service_role` key, DB password, S3
secret, Management PAT, and the Figma PAT. Everything reads from `.env`, so rotation is
a one-line change.

---

## Slice 1

Backend lives in `starpoint_backend/`. Applied to the live project and verified.

### Migration runner

`starpoint_backend/scripts/migrate.mjs` drives the Supabase Management API, so no
CLI and no Docker is needed. It tracks applied migrations in `schema_migrations`
with a checksum and refuses to run if an already applied file was edited, which
is what stops two environments quietly diverging.

    npm run migrate          apply pending migrations
    npm run migrate:status   show what is pending
    npm run seed             refresh reference data (idempotent)
    npm run test             run the row level security suite

### Schema

11 migrations, 24 tables, PostGIS 3.3.7 on Postgres 17.

Catalogue (`waste_types`, `bin_sizes`, `service_addons`, `subscription_plans`),
identity (`profiles`, `rider_profiles`, `addresses`), operations
(`pickup_requests`, `pickup_addons`, `pickup_status_events`), money (`payments`,
`payment_methods`, `subscriptions`, `event_plans`, `rider_earnings`,
`rider_payouts`), navigation (`pickup_routes`, `trip_progress`,
`rider_locations`) and support (`notifications`, `messages`, `issue_reports`,
`content_pages`, `app_settings`, `admin_audit_logs`).

Two rules shape the design. **Money is computed in the database**: `quote_pickup`
prices a job from the catalogue and a trigger refuses any client attempt to alter
`base_price`, `addons_price` or `discount`. **Status moves only along legal
edges**: `pickup_status_allowed` defines the state machine and a trigger enforces
it, writing an immutable audit row on every transition.

### Live navigation, comparable to Bolt or Yango

Built entirely on free open source services. The app calls OSRM for a route and
hands the result to `save_pickup_route`, which caches the polyline, distance,
duration and turn by turn steps. `push_rider_position` is then the single
heartbeat the rider app calls every few seconds: it records the position, advances
progress along the cached route, and recomputes the ETA in one round trip.

ETA is smoothed rather than trusted from the original estimate. An exponential
moving average over observed speed (weighted 0.7 to history) drives the countdown,
falling back to the routed estimate scaled by remaining distance, and then to
`estimate_duration_s` using a configurable Accra detour factor of 1.35 when no
route exists yet. That layering is what stops the countdown jumping around at
traffic lights.

`pickup_tracking` is the single call the customer's map screen makes, returning
rider position, heading, distance and time remaining, ETA, route geometry and the
current turn instruction. `trip_progress`, `pickup_requests`, `notifications` and
`messages` are in the Realtime publication, so the screen streams rather than
polls. The rider's phone number is exposed only while a job is actually in
flight.

`rider_performance` backs the rider app's performance screen with completion
counts, acceptance rate, distance driven and earnings over a window.

### Storage

Four private buckets with per-object policies keyed on the path's first segment,
so ownership is decided from the path without a lookup: `avatars`,
`pickup-photos`, `rider-documents`, `app-media`. Identity documents are readable
only by the uploader and an admin. Customer and rider can see each other's avatar
only while a job is live.

### Verification: 51 row level security tests, all passing

Run as real signed in users over HTTP against the live project, never through the
service role, because testing policies with a key that bypasses them proves
nothing. Every policy is asserted on both sides: what the user may do, and what
they must not.

Covered denials include: reading another customer's profile, pickups, addresses
or wallets; self promotion to admin; a rider approving themselves, going online
while unapproved, or inflating their own rating; editing catalogue pricing;
rewriting a booked price; assigning your own rider; skipping a status step;
forging a notification; writing to the audit log; and reading the migration
ledger. Concurrency is covered too: two riders claiming the same job resolve to
exactly one winner, and completing twice pays exactly once.

**The suite found three real bugs before any client code existed:**

1. **The service role was locked out of its own database.** Every guard trigger
   asked `is_admin()`, which reads `auth.uid()`. The service role has none, so
   Edge Functions, scheduled jobs and support tooling could never change a role
   or approve a rider. Fixed with `is_privileged()` in `0010`.
2. **`SECURITY DEFINER` changes privileges, not identity.** Inside
   `complete_pickup` the caller is still the rider, so bumping the rider's
   completed count tripped the verification guard and completion always failed.
   Fixed in `0011` with a transaction local flag the trusted functions set, which
   no client can forge because PostgREST exposes no way to call `set_config`.
3. **`review_rider` never worked.** A `case` over string literals is `text`, and
   Postgres will not coerce that into the `rider_status` enum, so approving a
   rider failed on every call. Fixed with an explicit cast.

---

## Slice 2

Auth end to end in both apps, against the live project.

### What was built

`lib/core/auth/` in each app holds `AuthRepository` (sign up, sign in, code
verification, resend, password reset, profile load and update, terms acceptance,
rider registration) and the domain types: `SpdUser`, `UserRole`, `GhanaPhone`
and `AuthValidators`.

Screens follow the Figma geometry exactly: `SignInPage` (hero photo behind the
rounded scrim, wordmark at 78,41 sized 205x169, title in 48/900, a 284 wide
control column), `SignUpPage` (233 high scrim, the three designed fields plus
the two legal toggles), `ConfirmCodePage`, `SplashPage`, plus `HomePage` built
from the Home frame's greeting card and six tile grid.

Routing has a single auth gate in `app/router.dart`. No screen navigates itself
after signing in or out; it changes auth state and the gate decides where that
lands, which is what keeps the back stack sane and stops two screens racing to
push the same destination.

### Backend configuration applied

| Setting | Before | After |
|---|---|---|
| `mailer_otp_length` | 8 | 6 |
| `mailer_otp_exp` | 3600s | 900s |
| `password_min_length` | 6 | 8 |
| `password_required_characters` | none | lower, upper and digit |
| `refresh_token_rotation_enabled` | off | on, 10s reuse interval |
| `site_url` | `http://localhost:3000` | `spd://auth-callback` |

### Deviations from the Figma design, for your review

1. **Email replaces phone as the credential.** The design signs in with a phone
   number and a 4 digit SMS code. SMS is a carrier cost with no free option, so
   per your decision the flow is password plus emailed code. Layout, geometry and
   styling are unchanged; only the field semantics differ. Phone is still
   collected at sign up as profile data, unverified until an SMS provider exists.
2. **The code is 6 digits, not 4.** Supabase rejects anything below 6
   (`mailer_otp_length: Too small: expected number to be >=6`), so the 4 digit
   design cannot be honoured while using Supabase auth.
3. **Google sign in is shown but not wired.** OAuth needs a configured provider
   and redirect. Rather than render a button that silently does nothing, it is
   dimmed and says so when tapped.
4. **Extrapolated screens** (no Figma source, built from the designed pieces):
   `ForgotPasswordPage`, the rider `HomePage` shell beyond its "Welcome" and
   "Hello, name" greeting, and `ContentPageView`.

### Blocker before launch: custom SMTP

Supabase's built in email is capped at **2 messages per hour** and
`rate_limit_email_sent` cannot be raised without custom SMTP:

    Custom SMTP required to configure RATE_LIMIT_EMAIL_SENT.

At that rate sign up is effectively broken in production, since every new
account needs a confirmation email. Three auth tests already skip for this
reason rather than reporting a false failure. Free or near free options that fit
the open source preference: self hosted **Postal** or **Mailu**, or a free tier
from **Brevo** (300 a day) or **Resend** (3000 a month).

### Bug found and fixed

`register_as_rider` could never complete. It promotes the applicant's role from
`user` to `rider`, but the profile privilege guard refuses a role change from a
non admin, and `security definer` does not change what `auth.uid()` reports. Every
application failed after already writing the rider row, leaving the account half
migrated. Fixed in `0012` with the same system write flag used in `0011`, plus a
guard so an already reviewed rider cannot reset themselves to pending by
resubmitting.

### Verification

| Check | Result |
|---|---|
| backend suite (`npm test` in `starpoint_backend`) | 68 tests, 65 pass, 3 skipped, 0 fail |
| user app | analyze clean, 53 tests pass |
| rider app | analyze clean, 53 tests pass |
| debug APKs | both built |

---

## Slice 3

Booking in the customer app, matching and claiming in the rider app.

### What was built

`features/pickups/` in both apps: domain models, a `PickupRepository` covering
the catalogue, quoting, addresses, booking, listing, cancelling, the rider feed,
claiming, status advance, completion and position reporting.

`RequestPickupPage` follows the Figma frame (node 21:104, 360x1574): search bar
at 38,73 sized 280x52, the map at 38,148 sized 280x392 with radius 43, the
resolved address below it, then Waste type, Pickup Time/Date and Bin Size as 284
wide dropdowns, the Pick and Wash option, the payment choices, and the Request
button that stays greyed until the form is complete, as designed.

`AvailableJobsPage` in the rider app lists open jobs nearest first with a real
PostGIS distance on each card.

### Mapping, entirely free and open source

`SpdMap` wraps `flutter_map` over OpenFreeMap tiles: no API key, no quota, no
billing, self hostable. OpenStreetMap's attribution requirement is met on every
map, which is a licence condition rather than a nicety. Zoom and recentre
controls follow the 43x108 pill in the Figma map frame, at 44 square touch
targets rather than the narrower drawn size.

### Design decisions worth noting

- **Price is never computed on the client.** The screen calls `quote_pickup` and
  displays the result; `create_pickup` prices it again on submit. A test asserts
  the two agree, because a quote that differs from the receipt would be the worst
  bug this flow could have.
- **Quoting is debounced** by 250ms, so changing a dropdown twice does not fire
  two requests.
- **An empty rider feed names its reason.** `nearby_pickups` returns nothing
  unless the rider is approved, online and has reported a position, so the screen
  says which of those is missing rather than showing a blank list.
- **Losing a claim race is ordinary**, not an error state: the message is plain
  and the feed refreshes.

### Bug found and fixed

**A rider could never release a job.** The status machine deliberately allows
`claimed -> pending` so a rider who cannot finish can hand the job back, and the
trigger implements that by clearing `rider_id`. But the update policy's
`with check` only sees the new row and demanded the caller still be the customer,
the assigned rider or an admin. Once the trigger cleared `rider_id` the row
satisfied none of those, so the write was rejected and the job stayed stuck on a
rider who had already given up on it. Fixed in `0013` by allowing exactly the
release shape: a rider may only produce a row that is unassigned and back to
pending.

### Test infrastructure fixed

Running the three suites in parallel exhausted Supabase's auth rate limits and
produced failures that had nothing to do with the code. `rate_limit_verify` and
`rate_limit_token_refresh` were raised on the project, and the runner now uses
`--test-concurrency=1` so the suites do not compete for the same budget.

### Verification

| Check | Result |
|---|---|
| backend suite | 86 tests, 83 pass, 3 skipped, 0 fail |
| user app | analyze clean, 53 tests, debug APK built |
| rider app | analyze clean, 53 tests, debug APK built |

The pickup flow suite proves the journey end to end: quote matches booked price,
the add on is recorded at its booked price, bin size multipliers scale correctly,
the pickup carries its own location so a later address edit cannot move a live
job, a nearby rider sees it with a real distance, the radius genuinely excludes
distant jobs, an offline rider sees nothing, a claimed job leaves the pool, the
full claim to complete walk records all six status events, earnings are net of
the configured commission, the rider can see the address only while the job is
live, and completing straight from `claimed` is refused.

---

## Slice 4

Live tracking for the customer, turn by turn navigation for the rider, and
completion. This is the slice that makes the service feel like Bolt or Yango.

### How navigation works

A route is fetched from OSRM **once per leg** and cached in `pickup_routes`.
Everything after that is computed locally by `NavigationEngine`:

- **Snapping.** Each GPS fix is projected onto the route line, so the marker
  follows the road instead of sitting in the building beside it. The projection
  works in a local flat approximation with longitude scaled by `cos(latitude)`,
  which over a segment of tens of metres is far more accurate than GPS itself.
- **Progress.** Cumulative distances are precomputed, so "how far is left" is a
  lookup rather than a walk over the whole line on every fix.
- **Off route.** A deviation over 45 m counts as off route, but a reroute needs
  **three consecutive** bad fixes. One dropout under a bridge must not trigger a
  reroute, and one wrong turn must.
- **ETA smoothing.** `EtaEstimator` keeps an exponential moving average of
  observed speed weighted 0.7 to history, with a floor below which the rider is
  treated as stopped. Raw distance over current speed is unusable: a rider at a
  red light has a speed near zero and an ETA near infinity. It falls back to the
  routed estimate scaled by remaining distance, then to a typical Accra pace.

The customer's screen reads `pickup_tracking` and re-reads it whenever
`trip_progress` changes over Realtime, then **interpolates the marker between
fixes** so the rider glides rather than teleporting every ten metres.

### Screens

`TrackPickupPage` follows the Figma "Check Pickups Status" frame: the stepper
with its check circles and rules, the 280x342 detail card at radius 25, and the
Edit and Delete pair at 129x38 radius 11. `NavigateJobPage` follows "map/
contact": the 121x46 Map View pill at radius 40 and the 360x144 sheet rounded 30
at the top. Completion opens the "Approval" card with its 90px mark, 32/900
heading and two 117x44 buttons at radius 18.

`ManagePickupsPage` backs both Manage Pickups and Request History, which the
design implies by giving both tiles a list of the same shape.

### Gap found and closed

**The rider had no way to contact the customer.** The Figma screen shows the
customer's name and a call button, but the profiles policy is
`id = auth.uid() or is_admin()`, so a rider cannot read a customer's row. That
default is right: a rider has no business browsing customers.

`job_details` in `0014` is the mirror of `pickup_tracking`, which already gives
the customer the rider's number only while a job is live. Same rule, opposite
direction: the assigned rider gets the customer's name and number for exactly as
long as they are working the job, and the number disappears the moment it ends.
Both directions are asserted in the tests.

### Extrapolated screens, added to the list for your review

The live map on the customer's status screen (the design has no map there, but
the backend streams position and watching a rider approach is the point of
tracking), the rider's instruction banner and status action button, and
`ManagePickupsPage`'s card layout.

### Verification

| Check | Result |
|---|---|
| backend suite | 104 tests, 101 pass, 3 skipped, 0 fail |
| user app | analyze clean, 77 tests, debug APK built |
| rider app | analyze clean, 77 tests, debug APK built |

24 of those app tests cover the navigation engine alone: snapping, progress
summing to the route length, clamping past the end, off route hysteresis,
instruction advance, degenerate routes (empty, single point, repeated point),
and ETA behaviour including the red light case and the no-data fallback.

The tracking suite proves the route is cached and superseded rather than
duplicated on reroute, that the heartbeat records position and recomputes ETA in
one call, that one slow sample cannot swing the countdown, that a rider cannot
push against someone else's job, and that contact details appear and disappear
with the job on both sides.

---

## Slice 5

Mobile money payments, subscriptions, event plans and rider payouts.

### Money never moves on a client's say so

`begin_payment` starts a charge; `settle_payment` is what marks money as
received, and it is **closed to clients entirely**. Only the payment service
(service role, an Edge Function) can call it, and the function re-checks
`is_privileged()` itself, so the grant is the outer of two locks. A test asserts
a customer calling it directly is refused and the status is unchanged.

The provider integration sits outside the database on purpose: Postgres has no
business making outbound HTTP calls on a user's request path. Swapping mobile
money providers never touches app code.

### Concurrency, which is where payment bugs actually live

| Hazard | Guard |
|---|---|
| Double tap on Confirm | `begin_payment` locks the target row, then returns the existing charge |
| Two concurrent charges | partial unique index on live payments per pickup |
| Replayed provider webhook | settling an already settled payment is a no-op, `paid_at` unchanged |
| One provider charge settling two payments | unique index on `(provider, provider_reference)` |
| Double payout request | earnings are locked and claimed in the same transaction |

All five are asserted.

### The Confirm payment sheet

Follows the Figma frame: the 316x141 card at radius 20 on `#312f2f`, the
authorisation line in 10/300, the rule, and the CANCEL and SEND pair in 14/700.
It reads like the USSD prompt a Ghanaian customer already knows, because that is
what they are about to approve on their handset.

After SEND it **waits on the payment row over Realtime** rather than closing
optimistically. A charge is only real once the provider settles it, and
pretending otherwise is how a customer ends up believing they paid when they did
not.

### Subscriptions

Created **past due, not active**: entitlement begins when the money lands, not
when the button is tapped. An active subscription discounts the base price of a
booking, cancelling a pickup hands the allowance back, and cancelling the
subscription keeps the period already paid for. All asserted.

### Deviation from the design

The Figma subscription screen renders the three plans as flat images, which
cannot carry a price that changes. These are real cards built from
`subscription_plans`, so a price change is a data change rather than a redesign.
The Event Plan screen's single "Contact Info." field is split into name and
phone, because the database validates the number and cannot do that on a blob of
free text.

### Bugs found and fixed

Three functions were dead on arrival, all caught by the suite:

1. **`begin_payment` never ran.** A `case` over string literals is text and will
   not coerce into the `payment_status` enum, so every charge failed at insert.
2. **`request_payout` never ran.** `select sum(...) ... for update` is rejected:
   FOR UPDATE cannot be combined with an aggregate. The lock and the total now
   run as two statements against the same set.
3. **`settle_payment` was unreachable.** Revoking EXECUTE from PUBLIC also
   removed it from `service_role`, and PostgREST hides functions the calling
   role cannot execute, so the payment service got "function not found" rather
   than a permission error.

The enum-cast fault had now appeared three times (`review_rider`,
`begin_payment`, `settle_payment`), so every migration was scanned for the same
shape. `settle_payment` was the last one; the remaining `case` assignments
target text, boolean or timestamp columns where the coercion is legitimate.

### Verification

| Check | Result |
|---|---|
| backend suite | 135 tests, 132 pass, 3 skipped, 0 fail |
| user app | analyze clean, 77 tests, debug APK built |
| rider app | analyze clean, 77 tests, debug APK built |

Every tile on the customer home screen now leads to a working feature.

---

## Slice 6

Notifications, the Report an Issue Form, the Waste Types reference, and profile
and settings, in both apps.

### What was built

**Notifications** stream over Realtime, so the list updates while it is open and
the bell badge on both home screens reflects the unread count without polling.
Everything is marked read on open, which is what a notification centre is for,
rather than hiding a "mark all read" action to hunt for. Unread is carried by
font weight rather than a dot, which stays legible at any text scale. A pickup
notification opens the customer's tracking screen, or the rider's job navigation,
which is each app's equivalent of the same destination.

**Report an Issue Form** follows the Figma "RIF" frame, including its exact
copy, and lists the reporter's previous reports with their status underneath. A
report can carry a pickup id, so support gets the context rather than a bare
complaint.

**Waste Types** reads its copy and its tints from `waste_types`, so the
reference screen and the booking screen can never disagree about what a stream
is or what colour it uses.

**Settings** groups payment, help and legal, with a wallet sheet that adds and
removes mobile money accounts. Typing a number **preselects the network it
belongs to**, so a customer does not have to know which prefix maps to which
operator. The Call support row is only offered when a number is actually
configured in `app_settings`, rather than opening an empty dialler.

### Verification

| Check | Result |
|---|---|
| backend suite | 135 tests, 132 pass, 3 skipped, 0 fail |
| user app | analyze clean, 77 tests, debug APK built |
| rider app | analyze clean, 77 tests, debug APK built |

Both apps now have a complete navigable surface: every home tile, the bell and
settings all lead to working screens rather than placeholders.

---

## Slice 7

The admin console, at `starpoint_discard_admin`. Next.js 16, React 19,
TypeScript, Tailwind 4, Supabase SSR.

### Security model

**Every query runs as the signed in operator, never as the service role.** Row
level security therefore applies to the console exactly as it does to the mobile
apps, which means its permissions are tested rather than assumed. An admin
console that bypasses RLS is a console whose permissions nobody has verified.

`proxy.ts` (Next 16 renamed middleware to proxy) refreshes the session and
redirects signed out visitors, using `getUser` rather than `getSession` so a
revoked token is actually rejected instead of trusted because a cookie still
looks well formed. That redirect is convenience, not the boundary: each page
re-checks the role, and the database refuses the query regardless.

Signing in is not the same as being allowed in. A customer's credentials are
valid, so the sign in form checks the role and **drops the session** if it is
not an administrator.

### Pages

Dashboard (live counts and revenue, latest bookings), Pickups (filterable),
Riders (approve and reject through `review_rider`), Users (search across name,
email and phone), Payments (collections plus a two step payout flow), Support
(issue triage and event plan requests), Content (pricing, legal copy and the
audit log).

Two deliberate choices: **payouts approve and pay in two steps**, because
approving says the amount is right while marking paid says the money left, and
collapsing them would make the record claim a transfer that had not happened.
**Resolving an issue requires the resolution text**, because the reporter sees
it, and closing tickets with nothing to show is how a support queue becomes a
place complaints go to disappear.

### Design

The admin has no Figma design: the third canvas is a single empty frame. It is
built from the same generated `tokens.css` as the mobile apps, so the three
systems read as one product rather than merely sharing a logo.

### Bug found, and it was live in the mobile apps too

**`pickup_requests.rider_id` references `rider_profiles`, not `profiles`.** The
rider name embed was written as a direct join to `profiles`, which PostgREST
rejects outright. The same broken query was in **both Flutter apps'**
`PickupRepository`, so the pickup list and rider job list would have failed at
runtime. Widget tests never caught it because they do not reach the network;
only running the real query against the real schema did.

Fixing it exposed a second fault: `rider_profiles` has **two** foreign keys to
`profiles` (`id` and `reviewed_by`), so the nested embed was ambiguous and had
to name the constraint. Both are now fixed in all four places.

### Test flakiness fixed

The auth suite passed on one run and failed on the next for the same
environmental reason: Supabase surfaces its email cap under several error shapes
depending on which limiter trips first, and the skip predicate matched only one.
Broadened, then confirmed stable across consecutive runs.

### Verification

| Check | Result |
|---|---|
| backend suite | 152 tests, 149 pass, 3 skipped, 0 fail, stable across runs |
| admin | typecheck clean, lint clean, 6 tests, production build succeeds |
| admin routing | `/sign-in` 200, `/` and `/pickups` redirect to sign in with `next` preserved |
| user app | analyze clean, 77 tests |
| rider app | analyze clean, 77 tests |

The admin suite runs the console's real selects twice over, once as an
administrator and once as a customer, so each page's data access is proven on
both sides. It also asserts that an admin still cannot browse customer mobile
money numbers, and that **nobody can rewrite the audit log, administrators
included**.

---

## Slice 8

Release hardening and CI.

### The banned character check, and why it nearly shipped broken

You asked for no em dashes. The first attempt used `grep -P` and reported a
clean tree across every file. It was a **false negative**: `grep -P` refuses
multibyte patterns in this locale, and its error was being swallowed by
`2>/dev/null`, so the check passed while testing nothing.

Rewritten in Node, it immediately found six real violations. A check that cannot
fail is worse than no check, because it is trusted.

`tools/check-characters.mjs` bans em dashes, en dashes, smart quotes and
ellipses across all tracked files. Smart quotes are included because they arrive
with copy pasted design text and then defeat searching for the same string.
Three exemptions, each for a reason: `design/` is a verbatim record of the Figma
file, `AGENTS.md` is rewritten by `next dev` on every run, and a line that
legitimately contains a banned character (normalising an en dash to a hyphen
requires writing one) can be marked with `allow-banned-character` rather than
weakening the rule globally.

### Release configuration

- **Launcher icons and splash** generated from the Figma logo for both apps,
  with the dark background so there is no white flash at launch.
- **Deep links** registered: `spd://` and `spdrider://`, matching the
  `uri_allow_list` already set on the Supabase project.
- **Release signing** reads `android/key.properties` when present and falls back
  to the debug key when it is not, so `flutter build --release` still works on a
  developer machine with no production secrets on it. `key.properties` is
  gitignored and `key.properties.example` documents it.
- **App bundle verified**: 57.8 MB AAB, which the Play Store splits per device.

### CI

`.github/workflows/ci.yml` runs four jobs: banned characters, both Flutter apps
in a matrix, the admin console, and the database suite. Notable choices:

- `fail-fast: false` on the app matrix, so one run tells you whether a break is
  shared or local to one app.
- The database job is skipped for pull requests from forks, since it creates
  real accounts against a real project and a fork cannot be given the secrets.
- `flutter analyze --fatal-infos` rather than plain analyze, so style drift
  fails the build instead of accumulating.

Turning on `--fatal-infos` and `dart format --set-exit-if-changed` surfaced nine
real lint violations that plain `flutter analyze` had been passing over. All
fixed rather than the check relaxed.

### Verification, exactly as CI runs it

| Check | Result |
|---|---|
| Banned characters | clean across 257 tracked files |
| user app | format clean, analyze `--fatal-infos` clean, 77 tests |
| rider app | format clean, analyze `--fatal-infos` clean, 77 tests |
| admin | typecheck clean, lint clean, 6 tests, production build |
| backend | 152 tests, 149 pass, 3 skipped, 0 fail |
| Release artefacts | debug APKs and a release AAB built |

---

## Where this stands

All four systems are built, wired to the live project and tested. **306 tests**
across the stack, all green.

### The two things that need you

1. **Custom SMTP is a launch blocker.** Supabase's built in email is capped at
   two messages an hour, and `rate_limit_email_sent` cannot be raised without
   configuring SMTP. Every sign up needs a confirmation email, so registration
   does not work in production until this is done. Three tests skip on this and
   say so rather than reporting a false pass.
2. **Rotate the shared credentials**: Supabase `service_role` key, database
   password, S3 secret, Management PAT and the Figma PAT.

### Deviations from the Figma design, all deliberate

Email replaces phone as the credential and the code is six digits, because SMS
has no free option and Supabase refuses codes shorter than six. Google sign in
is rendered dimmed and says so, rather than being a button that does nothing.
Subscription plans are real cards rather than the flat images the design uses,
because an image cannot carry a price that changes. The admin has no Figma
design at all and is derived from the same tokens.

Screens with no Figma source, built from the designed pieces: forgot password,
the rider home shell beyond its greeting, the content page view, the live map on
the customer's status screen, the rider's instruction banner, and the manage
pickups list.

### Not built

Google OAuth, FCM push (Realtime and local notifications cover the app while it
is open), a live payment provider (the flow is complete against a pluggable
interface and settles through the same code path), and offline write queuing.

---

## Realtime, verified

Asked directly whether Realtime was production grade, the honest answer at that
point was **no**: the apps claimed to stream rather than poll, and none of it
had been tested. `tests/realtime.test.mjs` now covers it over real websockets
with real user JWTs.

### The bug that verification found

**`payments` was never in the Realtime publication.** The Confirm payment sheet
subscribes to its payment row so it reacts the moment the provider settles,
rather than closing optimistically and telling a customer they have paid when
they might not have. That design was right, but the table was not published.

The failure mode was quietly bad rather than obvious: `.stream()` still returns
the initial row, so the sheet looked like it worked. It simply never received
the update. A customer who approved the prompt on their handset would sit on
"Waiting for approval" indefinitely, reasonably conclude the payment had failed,
and pay again. Fixed in `0018`, along with `subscriptions`, which activate on
settlement and should reflect that without a pull to refresh.

### Row level security is enforced on the socket

This was the thing most worth proving. If Realtime delivered rows a subscriber
could not `SELECT`, every claim that the database is the security boundary would
be false for the streaming path.

Five tests subscribe **without any client side filter**, which is what a
careless client does, and assert nothing leaks: another customer's
notifications, another customer's pickup updates, another customer's live trip
position (which is location data about a named person's home), another
customer's payment settlement, and a private job conversation. All clean.

### What the library already handles

Checked rather than assumed, in the resolved package sources:

- **Token refresh reaches the socket.** `supabase` wires
  `auth.onAuthStateChangeSync` into `realtime.setAuth(token)`, and falls back to
  the anon key on sign out. Without this, subscriptions would silently stop
  delivering once the JWT expired.
- **Reconnection** uses `RetryTimer` with stepped backoff in `realtime_client`.

### Known limits, deliberate

- **`REPLICA IDENTITY` is `default`** on the published tables, so DELETE events
  carry only the primary key and cannot be filtered by RLS. Nothing in either
  app consumes DELETE events, and raising it to `FULL` would increase WAL volume
  on `trip_progress`, which is the highest frequency table in the system. Left
  as is deliberately; if a future feature needs deletes or the previous row, it
  needs `REPLICA IDENTITY FULL` on that table first.
- **`messages` is published and RLS verified, but no client subscribes yet**,
  because the in-pickup chat UI is not built. The backend side is proven and
  ready for it.

### Verification

| Check | Result |
|---|---|
| Realtime suite | 11 tests, all pass |
| Full backend suite | 163 tests, 160 pass, 3 skipped, 0 fail, two consecutive clean runs |

The suite remains sensitive to Supabase's two-per-hour email cap, which is the
same SMTP blocker recorded above.

---

## Cross-cutting concerns

Audited each of the seven against the actual code rather than assumed. Four were
already in place; three were genuine gaps, and one of those was a live bug.

### Idempotency: was broken, proven and fixed

**A double tap booked two pickups and charged the customer twice.** Demonstrated
before fixing, with two concurrent `create_pickup` calls producing
`SPD-5B5AF0` and `SPD-2E3B65`. That is not a rare edge: it is what an impatient
tap on a slow connection produces, which is the normal case for this service.
Payments were already guarded by a partial unique index; booking was not.

The fix is a client generated request id, held for the life of the form and
reused across retries. A partial unique index makes the guarantee real under
true concurrency, where a read-then-write check would still race, and the insert
catches `unique_violation` to return the winner's row and hand back the
subscription allowance it had provisionally consumed.

**Adding the parameter caused a second, worse fault.** `create or replace
function` matches on signature, so adding `p_client_request_id` produced an
*overload* rather than replacing the function, and PostgREST refused to call
either: booking failed outright. Dropped explicitly in `0020`, which also adds a
guard that raises if either function ever has more than one signature again.

### Caching and local storage: was absent, now built

There was no on-device cache at all. On the connections this service runs on,
a cold start showing nothing until the network answers is a usability failure
rather than a polish item.

`LocalCache` stores reference data and list snapshots in `shared_preferences`
with per-entry expiry. Deliberately not a database: nothing in it is a source of
truth, and losing it costs one refetch. `cachedFetch` paints from cache first
and refreshes behind it, and **falls back to cache when the fetch fails**, so an
offline customer sees what was true last time rather than an error over data
they can perfectly well read. Cleared on sign out, because one person's pickups
must not sit on the handset when the next person signs in.

### Lazy loading: was absent, now paged

Every list fetched its full result set. `loadMyPickups` is now paged, requesting
one extra row to learn whether another page exists without a second count query.
`InfiniteScroll` triggers on pixels rather than an item index, because rows here
vary in height. The load-more guards matter more than the fetch: without them a
fast scroll queues several requests for the same page and appends it repeatedly.

### Debouncing: was partial, now applied where it matters

Only quoting was debounced. The pickup search now debounces too, so typing costs
one rebuild rather than one per keystroke, and `Debouncer.dispose` cancels
pending work, because a timer firing into a disposed widget is a crash rather
than a wasted call.

### Already in place

**State management**: Riverpod throughout the apps with `autoDispose` on
screen-scoped providers; React Server Components in the admin with client
components only where interactivity requires them. **Optimized API calls**:
PostgREST embeds avoid N+1, the dashboard runs its counts as parallel `head`
queries rather than downloading rows to count them, and routes are cached so
OSRM is called once per leg rather than per GPS tick. **Clean architecture**:
`domain / data / presentation` per feature with dependencies pointing inward.

### Verification

| Check | Result |
|---|---|
| backend | 169 tests, 166 pass, 3 skipped, 0 fail |
| user app | analyze `--fatal-infos` clean, 100 tests |
| rider app | analyze `--fatal-infos` clean, 100 tests |
| admin | typecheck clean, 6 tests |

23 new app tests cover the primitives directly: expiry, corrupt entries,
offline fallback, cache isolation on clear, paging state transitions, debounce
collapsing and cancel-on-dispose, and the scroll trigger not firing on a short
list.

---

## Device testing: three defects found on real hardware

Running on a Galaxy S21 surfaced three faults that no automated check had
caught, because all of them live in startup and platform packaging rather than
in logic.

### The app hung on the splash screen forever

`main` awaited `initSupabase()` **before** `runApp`. Running without
`--dart-define-from-file=env.json` made `assertConfigured` throw, the zone
handler logged it, and `runApp` was never reached. The native splash therefore
stayed on screen indefinitely:

    Uncaught: Bad state: SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY are not set.
    #2  main.<anonymous closure> (main.dart:37:11)

An infinite splash is the worst failure mode available: it reads as a hang,
gives the user nothing to act on and support nothing to work from.

The fix is structural rather than a patch to the config check. `_start()` now
wraps the whole bootstrap and **always calls `runApp`**, rendering
`BootstrapFailurePage` on failure. It distinguishes a configuration mistake from
a connection problem, because telling a developer with an unconfigured build to
"check your connection" sends them looking in entirely the wrong place. It shows
the raw error, and retry re-runs the bootstrap.

To stop the trap being hit at all: each app now has `.vscode/launch.json`,
`run.ps1` and `run.sh` that pass the flag, and the scripts copy
`env.example.json` into place when it is missing.

### The logo was cut off

`logo.png` is 2100x1500 with artwork running edge to edge. Both the launcher
mask and the Android 12 splash place a source image on a fixed canvas and clip
the overflow, so the wordmark rendered as "R POINT DISCAR".

The fix is a correctly shaped source rather than different splash settings:
`tools/make_splash_asset.dart` composes a 1152x1152 canvas with the artwork
inset to 60 percent, so nothing sits near an edge for the platform to clip.
Android 12 masks the splash to a circle over roughly the middle third, which is
what sets that ratio. Both the splash and the launcher icon now use it.

### The launcher name was the package name

Both apps showed their Dart package name under the icon. Now **Starpoint
Discard** and **SPD Rider**, set on Android and iOS. Short enough not to be
truncated, and distinct so a rider with both installed can tell them apart.

### Verification

| Check | Result |
|---|---|
| user app | analyze `--fatal-infos` clean, 106 tests, APK built |
| rider app | analyze `--fatal-infos` clean, 106 tests, APK built |
| splash images | 1152x1152 square, artwork inset 691x494 |
| backend and admin | unchanged and green |

Six new tests pin the startup behaviour: that a frame always renders, that a
configuration error is named as one rather than blamed on the network, that the
raw error is shown, and that retry actually re-runs the bootstrap.

---

## SMTP configured, and the launch blocker closed

Gmail SMTP is live on the project and **the suite now runs fully green with
nothing skipped for the first time: 169 tests, 169 pass, 0 skipped.**

The three auth tests that had been skipping since Slice 2 now execute, which is
the real proof rather than a 200 from a config call: they send several genuine
confirmation emails in a single run, which the old two-per-hour cap made
impossible.

| Setting | Value |
|---|---|
| Host | `smtp.gmail.com:587` |
| Sender | `asuleimanxcelsz@gmail.com`, as "Starpoint Discard" |
| `rate_limit_email_sent` | raised 2 to 100 per hour, which Supabase refused outright before SMTP existed |

The sender address has to match the authenticated mailbox, because Gmail
rewrites a From that does not and the message then misattributes.

## Email templates

14 templates in `starpoint_backend/emails/`, each written as **both HTML and
plain text**. The text part is not a courtesy: without it spam filters score the
message worse, and clients set to refuse HTML show nothing at all.

    npm run emails:preview   render every template into one reviewable page
    npm run emails:upload    push the six auth templates to the project

Six are Supabase auth templates (confirmation, recovery, magic link, email
change, invite, reauthentication) and are uploaded to the project. Eight are
transactional (pickup booked, pickup completed, payment receipt, payment failed,
subscription active, rider approved, issue resolved, event quote) and are
rendered by the sending code.

Keeping the source in the repository rather than only in a dashboard textarea is
what makes them reviewable and diffable.

### Why they are built the way they are

Email is not the web, and designing as though it were is how templates break in
the clients that matter most.

- **Table based layout.** Flexbox and grid are unreliable across clients; tables
  are the one primitive every client renders the same way.
- **The animated masthead is progressive enhancement.** Apple Mail and iOS Mail
  animate the drifting gradient. Gmail and Outlook strip `@keyframes` entirely
  and show the solid brand background set inline underneath. Both read as
  intentional, which is the bar: an animation that breaks the layout when
  stripped is worse than no animation.
- **No external images.** Many clients block remote images by default or route
  them through a proxy, so a template that depends on one arrives broken. The
  identity is type and colour only.
- **Preheader text** so the inbox list shows a useful line rather than the first
  words of the body.
- **Light mode override** via `prefers-color-scheme`, since a dark-only email
  looks wrong in a light inbox.
- **Reduced motion respected.**
- The one time code is rendered large, monospaced and selectable, because
  copying it is the single most common thing anyone does with these messages.

### Gmail's limits, which matter at scale

Gmail is fine for launch and testing but is not a transactional sender. A free
account allows roughly **500 messages a day** (2000 on Workspace), and
deliverability from a personal mailbox degrades as volume rises. When signups
outgrow that, move `smtp_*` to a real transactional provider; nothing else has
to change, since the templates and the code path stay identical.

### The logo in email

The masthead now carries the real logo. Getting it there needed a decision,
because the obvious options do not work:

- **`data:` URI.** Gmail strips these from `img src` outright. Not viable.
- **CID attachment.** Works well, but Supabase auth composes and sends these
  messages itself and exposes no way to attach. Not available.
- **Hosted image.** The only option that works, so that is what is used.

`tools/make_email_logo.dart` produces a 360x257 PNG at 8.2KB, twice its 180px
display size because email has no `srcset` and retina sharpness comes only from
over-sizing and scaling down with explicit `width` and `height` attributes,
which Outlook needs as attributes rather than CSS. Transparency is kept so it
sits on the animated gradient without a box behind it; the masthead is always
dark regardless of the reader's colour scheme, so light artwork on transparency
is safe.

It is served from a dedicated **public** `email-assets` bucket, because an email
client fetches with no session. Keeping it out of the app buckets makes that
exposure deliberate rather than buried. The URL is derived from `SUPABASE_URL`
at render time, so changing project does not leave every email pointing at the
old one.

**Blocked images are handled rather than ignored.** Many clients hide remote
images until the reader allows them, so the `alt` text is styled as the
wordmark. When the image is blocked the masthead degrades to exactly the
typographic lockup it replaced, not a broken icon.

### Two faults found while wiring this up

**Subjects were silently not saving.** Content lives under
`mailer_templates_<type>_content` but the subject is `mailer_subjects_<type>`,
not the symmetric name. The Management API accepts unknown keys and drops them,
so the first upload returned 200 while every subject stayed at the Supabase
default. Caught by reading the stored config back rather than trusting the
response code.

**Every security notification was disabled.** Supabase ships
`mailer_notifications_password_changed_enabled` and its siblings off. "Your
password was changed" is frequently the only warning a user gets that their
account has been taken over, so both are now branded, enabled, and uploaded with
the rest rather than left to a dashboard toggle nobody remembers.

Eight auth templates now live on the project, all carrying the logo and their
own subjects, verified by reading the config back.

---

## Maps fixed, and address autocomplete built

Reported: maps not working anywhere, and address fields should suggest places as
the user types.

### The maps were pointed at the wrong kind of tile

`SPD_TILE_URL` defaulted to `tiles.openfreemap.org/planet/{z}/{x}/{y}.png`.
OpenFreeMap serves **vector** tiles only. Every raster request came back
**HTTP 200 with a zero byte body**, so flutter_map handed nothing to the Android
image decoder, which is the whole of the reported log:

```
Failed to create image decoder with message 'unimplemented'
Exception: Invalid image data
```

repeated once per tile, forever, on every screen with a map.

Three things made this survive a full build and test pass:

1. **The status code said success.** No error handling anywhere in the stack
   looks past a 200, so nothing retried, logged or reported.
2. **`errorTileCallback` was empty.** The one hook that could have surfaced it
   discarded every failure.
3. **A blank grey map is plausible.** It reads as "no data here" rather than
   "this is broken".

**Fixed** by moving to CARTO's `dark_all` basemap, which renders the same
OpenStreetMap data, needs no key, and is dark so the map sits inside the palette
instead of fighting it. `{s}` spreads load over four hosts and `{r}` requests
@2x tiles on dense screens, so the map is no longer the one soft thing on a
sharp display. Verified live to zoom 20 over Accra.

Also fixed alongside it:

- `errorTileCallback` now counts failures and, after six consecutive ones, logs
  once with the configured URL and shows a small "Map not loading" notice. A
  blank map now explains itself.
- `maxNativeZoom` raised from 19 to 20, which the source serves.
- Attribution reads from `SpdEnv.tileAttribution` and credits CARTO as well as
  OpenStreetMap, which both licences require. Pointing the app at another source
  can no longer leave it crediting one it stopped using.

Nominatim and OSRM were checked at the same time and were working correctly.
Only the tile source was broken.

### The test that would have caught it

`starpoint_backend/tests/geo_services.test.mjs`, 9 tests. It reads the configured
URLs **out of `env.dart`** rather than restating them, fetches a real tile over
Accra, and asserts the bytes carry a PNG, JPEG or WebP signature and exceed a
kilobyte. Subdomains, the @2x variant and zoom 20 are each fetched too.

Confirmed to fail against the old configuration and pass against the new one, so
it is a check that can actually fail. An earlier draft of the zoom test asserted
only `status === 200` and passed against the broken source; it now reads the
body, because a check that cannot fail is worse than no check.

### Address autocomplete

`GeoService.search` existed and worked, and had **no callers**. Every address
field was free text or worse:

- **Request Pickup**: the "search bar" was a label that opened a list of already
  saved addresses. There was no way to add one, so a new account could not
  save a first address and therefore **could not book at all**. The "Add an
  address" button opened the same list and reported that it was empty.
- **Event Plan**: a plain text field. `book_event_plan` has always accepted
  `p_lat` and `p_lng`, but the screen never sent them, so every event was stored
  with a null location and no crew could be routed from the record.

**Built** `SpdAddressField` in `core/geo/`, shared by both apps. The visible part
is a suggestion list; the part that matters is underneath:

- **Debounced** at 400 ms, so a ten letter street costs one request rather than
  ten. Nominatim's usage policy asks for at most one request a second.
- **Sequenced.** A response for a superseded query is dropped. Without this, a
  slow "Osu" can overwrite the results for "Osu Oxford Street" and show the user
  results for text they have already typed past.
- **Floored at three characters**, below which results are meaningless and the
  request is pure cost.
- **Use my current location**, which reverse geocodes so the user can read a
  street name and confirm it is right.
- Empty, error and pending states, since a silent empty list reads as broken.

Wired into both address fields. Request Pickup's sheet now searches, shows the
picked place for confirmation, takes an optional Ghana Post digital address, and
saves through the existing `saveAddress`, making the first address reachable.
Event Plan now sends coordinates with the booking.

`address_field_test.dart`, 10 tests in each app, covers the debounce collapse,
the stale response guard, selection reporting coordinates, and that a pending
search after disposal cannot crash the screen the user moved to. Writing them
surfaced a real defect: the suggestion list painted its own background over the
`ListTile`s, which suppressed the tap ripple, so a tap gave no feedback at all.

### Verified

- 178 backend tests, 0 skipped
- 116 tests in each Flutter app, both analyze clean
- Admin lints and builds
- 299 tracked files, no banned characters

---

## Three data failures, the subscription trap, wrapping text, and a bottom nav

Reported from a device: a booked pickup could not be opened anywhere, choosing
a subscription plan was a one-way trap, words were wrapping and clipping, and
the landing screens should become a bottom navigation bar with a real
dashboard.

### One defect broke three screens

The notification opened onto "Something went wrong", and Request History and
Manage Pickups both showed "Could not load". All three were the same bug.

`_pickupSelect` asks for `addresses(street, locality, region, location)`, with
no `id`, but `Pickup.fromRow` fed that map into `Address.fromRow`, which casts
`id` non-nullably. `address_id` is `not null` in the schema, so **every**
pickup row threw a `TypeError`. `guard()` catches with a bare `catch`, and
`mapSupabaseError` fell through to its generic branch, so a client side parse
bug was reported to the user as a server error.

Booking still worked because `create_pickup` returns a flat `pickup_requests`
row with no `addresses` key, so the crash only ever happened on the way back
out. That is why a pickup could be created but never read.

**Fixed** by removing the coupling rather than adding `id` to the select. The
pickup only ever wanted the one line summary, so it now builds that from the
three fields it already has. `Address.fromRow` stays strict, which is correct
for reads of the `addresses` table itself. Adding `id` would also have worked
and would have left the next embed free to break the same way.

`mapSupabaseError` now recognises a `TypeError` or `NoSuchMethodError` as our
fault and logs it in debug builds. The user sees the same sentence, because
there is nothing they can do either way, but it no longer looks like an outage.

### The subscription trap

Tapping a plan calls `subscribe`, which creates the row as `past_due` by
design: entitlement starts when the money lands. The page then treated any live
row as a commitment and disabled every plan card, and rendered the cancel
action only when the status was **not** past due, which is exactly the state a
user is in before paying. An unpaid wrong choice was permanent and survived a
restart.

The database always allowed the way out: `cancel_subscription` has no status
guard, and `subscribe` refuses only over an `active` subscription. This was a
dead end in the UI on top of a backend that was fine.

Unpaid plans are now switchable and discardable; paid ones still lock, which is
correct. Switching cancels before subscribing, because the unique index covers
only `active` rows, so two `past_due` rows are insertable and
`loadMySubscription` reads with `maybeSingle`, which would then throw.

### Text that wrapped and clipped

`SpdPrimaryButton` rendered its label at 20px inside a fixed height box with no
`maxLines` and no overflow rule, so two word labels broke onto a second line and
then clipped. The theme's own button style is 16px, so the button widget was the
outlier rather than the norm.

Added `SpdFittedLabel`: one line, never truncated, shrinks only when it has to.
Short labels give up a little size instead of their shape; prose still wraps.
Applied to the shared widgets, then to the label and value rows where an
unflexed sibling was taking its width first.

### Bottom navigation and two new dashboards

Both apps were flat stacks with no shell: the user landed on a grid of six
identical tiles, the rider on a screen with one button. Getting between two
features meant going back to home first.

Both now use `StatefulShellRoute.indexedStack`. The user app has Home, Pickups,
Alerts and Profile with a raised centre Book action; the rider app has Home,
Jobs, Earnings and Profile. Flows and detail screens are pushed on the root
navigator so they cover the bar rather than appearing trapped in a tab.

`/manage-pickups` and `/request-history` were always one screen with a flag
flipped, so they collapsed into one Pickups tab with an Active / History
switch. Both old paths redirect, so any link already sent still resolves.

**The bar** is hand rolled, because the theme has no `navigationBarTheme` and
the Material component fights this palette. A pill slides between slots on an
overshooting curve, the selected icon fills in by animating the Material
Symbols `FILL` variable font axis from 0 to 1 rather than swapping glyphs, and
the label brightens and lifts. The centre action is a circle that breaks the
line of the bar, with haptics and a press scale. Everything routes through
`SpdMotion.resolve`, so reduce motion collapses it to its final state, and the
height adapts to the gesture inset.

The bar has **five slots over four destinations**, so every slot after the
action is offset by one. That mapping is derived from the slot list rather than
hardcoded, because getting it wrong does not crash: it quietly selects the
neighbouring tab.

**The user dashboard** answers questions instead of listing links: a live
pickup card with a pulsing dot when something is in progress, an allowance ring
for the subscription, counts from the customer's own history, and the smaller
features as chips. Every figure comes from a provider that already existed.

**The rider dashboard** leads with the online toggle, whose card changes colour
with the state so it is readable at a glance, then nearby job count, the active
job, and earnings. The new **Earnings tab** calls `rider_performance`, which
has been in the database since the navigation slice, granted to `authenticated`
and covered by the backend suite, and which **no screen had ever called**. A
rider could not see a single figure about their own work, including what they
had been paid. It needed a provider, not a query.

`riderProfileProvider` moved out of the old home screen into
`features/rider/data/`, absorbing the near duplicate `riderStatusProvider`. With
every tab mounted at once, the two would have fetched the same row twice on
every start.

### Verified

- 163 tests in the user app, 156 in the rider app, up from 116 each
- 178 backend tests, unchanged, since parts one and two were client side
- Both APKs build; `lib/core` byte identical across the two apps
- 309 tracked files, no banned characters

The pickup parse, subscription and overflow tests were each run against the old
code first and confirmed to fail. One of them found a real defect while being
written: the suggestion list painted its own background over its `ListTile`s,
which suppressed the tap ripple entirely.

---

# Premium rebuild

A second phase, on top of the eight slices above. Plan of record:
`.claude/plans/meticulously-go-through-it-snug-jellyfish.md`.

Goal: one authored design system across all three apps, Mapbox maps and bespoke
turn by turn navigation, a floating liquid glass bottom bar, first run
onboarding, and an operations console with complete CRUD. Every existing test
stays green; the surface changes, the proven behaviour does not.

| Slice | Scope | State |
|-------|-------|-------|
| R1 | Design system foundation | **done and verified** |
| R2 | Mapbox platform layer | **done and verified** |
| R3 | Mapbox Directions and the richer route model | **done and verified** |
| R4 | Floating liquid glass bottom bar | **done and verified** |
| R5 | User app: onboarding and auth screens | **done and verified** |
| R6 | Theme migration across every screen, both apps | **done and verified** |
| R7, R8 | User app: booking pin first, live tracking | **done and verified** |
| R9 | User app: remaining screens | not started |
| R12 | Rider app: Mapbox turn by turn navigation | **done and verified** |
| R10, R11 | Rider app: applying to ride, jobs feed | **done and verified** |
| R13 | Backend migrations for admin | **done and verified** |
| R14 | Admin design system, shell and dialogs | **done and verified** |
| R15 to R18 | Admin CRUD | **done and verified** |
| R19 | Admin live operations map | **done and verified** |
| R20 | Character sweep and final verification | **done and verified** |
| Payments | The provider Edge Function, deployed | **done and verified** |

---

## Slice R1: design system foundation

### The palette was recovered, not designed

The old tokens came out of a Figma file with 0 published styles and 0 published
components, by frequency analysis of raw node fills. The result still showed it:
`neutral5502` at `#6f6f6f`, `neutral5503` at `#6e6e6e` and `neutral550` at
`#7b7b75` were three names for the same grey, and `surface` was a flat `#3d3d3d`
mid grey that fought every colour placed on it. Spacing could not be recovered at
all, because the file uses absolute positioning with no auto layout.

`design/tokens.json` is now **authored by hand** and is the source of truth. It
carries a brand ramp, a 14 step neutral ramp with a green black undertone, 35
semantic roles, glass tokens, a real type ramp and six shadows.

### The two themes are now peers, and the light one was broken

`SpdTheme._build(Brightness)` took a brightness but then read `SpdColors.*` for
both themes, so the light theme was built from the dark tokens. It existed on
paper and would have rendered near white text on a white scaffold. Nothing caught
it because nothing ever selected it: `themeMode` is pinned to dark.

Both themes are now built from their own roles, and `design_tokens_test.dart`
asserts it. That test was run against the old shape first and fails on it.

**Light is deliberately not switched on yet.** Around 500 call sites still read
`SpdColors.textPrimary` and friends, which are permanently the dark roles, so
flipping the app to `ThemeMode.system` today would paint near white text onto a
light scaffold. `context.spd` is the migration path, and screens move onto it as
they are rebuilt. The same reasoning removed the `prefers-color-scheme` block
from the generated CSS: the admin's components still hardcode `border-white/10`
and similar, so an auto switch would hand a light mode operator a broken console.
Light is explicit opt in via `data-theme` until those components read tokens.

### Contrast is gated on both themes, and the gate caught a real failure

`checkContrast` previously ran four checks against the dark theme only, and only
threw behind an opt in `--strict` flag, so a failure printed `FAIL` and exited 0.

It now runs **32 checks across both themes** and throws by default. Turning that
on immediately caught one: white on the light theme's amber reached 4.28:1
against a 4.5 minimum. Fixed by deepening the accent to `#a05f00`, which was
chosen by solving for the constraint rather than by eye.

A gate that cannot fail is worse than no gate, because it is trusted. This is the
second time that exact fault has appeared in this repo, after the `grep -P`
character check.

### Generated, so the two themes cannot drift apart

`SpdPalette` is emitted by the generator rather than written by hand: 35 roles,
two const instances, one per theme. A role present in one theme and missing from
the other is a component that cannot be themed, and hand maintaining two 35 field
classes is how that gap appears. Now it is a compile error.

`lerp` snaps at the midpoint instead of interpolating 35 roles, because a theme
switch is discrete and a half interpolated palette is never a state worth
rendering. Writing the test for this surfaced the consequence: `MaterialApp`
animates a theme change, so a test that swaps themes has to settle before the new
palette is in place.

### lib/core duplication is now enforced rather than trusted

`lib/core` is byte identical across both apps and carries the design system, the
Supabase wiring and the geo stack. Keeping each app folder standalone is worth
it, but every core change has to land twice, and the whole history of this repo
is mirrored double edits. That holds until the day one of them is forgotten.

`tools/sync-core.mjs` makes the user app canonical and copies core into the rider
app, and CI asserts the trees match. The duplication stays; the drift cannot.
Verified in all three modes: it detects a perturbed file, exits non zero, repairs
it, and reports identical afterwards.

### Two pre-existing faults found and fixed

1. **The CI format gate was red on master.** `dart format` is pinned to Flutter
   3.44.1 in CI, and the committed sources do not satisfy that version's
   formatter. Confirmed by formatting the committed blobs out of git rather than
   the working tree: 18 files across the two apps already failed. Formatted.
2. **CI push runs had never fired.** The workflow triggers on pushes to `main`
   and the only branch in the repo is `master`, so only pull request runs ever
   ran. Now triggers on both.

### New primitives

`SpdGlassPanel` is the glass surface the floating bar and map overlays need. Three
things make it read as glass rather than a dimmed box, and all three are easy to
omit: the blur is clipped to the same shape as the fill, or it leaks past the
rounded corners, since a `BackdropFilter` is unbounded; a hairline border, or it
dissolves into a busy background such as a map; and an inner highlight along the
top edge. The shadow is painted by an outer box, because a shadow drawn by the
same box as a translucent fill shows through it.

`SpdMotion` gains `spring` and `snap` curves and a `deliberate` duration.
`SpdScaleTap` gives press feedback where a Material ripple has no surface to
spread on, such as over a map. `SpdPulse` is the live indicator, and reduce
motion **stops** it rather than shortening it: a looping animation has no final
state to collapse to, so it renders a static child instead.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean across 321 tracked files |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, **172 tests** (was 163) |
| rider app | format clean, analyze `--fatal-infos` clean, **165 tests** (was 156) |
| admin | typecheck clean, lint clean, 6 tests, production build succeeds |
| Contrast gate | 32 checks, both themes, all pass, throws on failure |
| Generator output | format clean and idempotent, so regenerating cannot turn CI red |

The nine new tests per app cover both palettes being real and not swapped, each
theme building from its own roles, `context.spd` resolving and falling back,
`SpdGlassPanel` blurring and its opaque fallback, `SpdScaleTap`, and `SpdPulse`
under reduce motion. The palette tests were run against the old theme first and
confirmed to fail.

---

## Slice R2: Mapbox platform layer

`flutter_map` over CARTO raster tiles is gone. Both apps now render through
`mapbox_maps_flutter` 3.33.0, with the basemap tinted to the authored palette.

### The downloads token question, settled before writing any code

Most guides for this SDK tell you to put a secret `sk.*` token in
`MAPBOX_DOWNLOADS_TOKEN` or `SDK_REGISTRY_TOKEN` so Gradle can fetch the native
Android SDK. That is now wrong, and following it with the public token actively
breaks the build. Checked directly rather than assumed:

| Request | Result |
|---|---|
| Unauthenticated GET of `api.mapbox.com/downloads/v2/releases/maven/.../android-11.17.0.pom` | **200** |
| Same URL with `-u mapbox:pk...` | **403** |

So the artifacts are public and no credential is configured anywhere. The real
Android build later confirmed it: the APK links the native SDK with no token in
`gradle.properties` and no `~/.netrc`.

### Two real build failures, both ours rather than Mapbox's

**1. `Could not find method kotlin()`.** `mapbox_maps_flutter_mobile` decides
whether to apply `kotlin-android` from the AGP major version: at AGP 9 it assumes
Kotlin is built in and skips it, then uses a `kotlin { }` block of its own. This
project runs AGP 9.0.1 with `android.builtInKotlin=false`, so that subproject got
no Kotlin plugin at all and failed evaluating its own build file.

Turning built-in Kotlin on was tried and is not viable: AGP 9 then rejects the
other plugins in the graph that still apply KGP explicitly, and the build fails
further upstream in `app_links`. The two requirements genuinely contradict each
other under AGP 9.

The fix is narrow: the root `build.gradle.kts` applies `kotlin-android` for that
one subproject, hooked to `plugins.withId("com.android.library")` so it lands
after the Android plugin and before the subproject's own `kotlin { }` block runs.
Flutter prints a forward-compatibility warning that a future version will fail on
plugins applying KGP, which is a real thing to watch: it needs Mapbox to migrate.

**2. iOS deployment target.** Was 13.0 in both apps, and the SDK needs 14. Raised
to 14.0 in all six build configurations. This one is config-correct but
**unverified by a build**, since there is no macOS here to compile iOS.

### The map renders, and that was proven on a device

A successful build says nothing about whether a map draws. This codebase already
shipped a map that built, passed every test, returned HTTP 200 for every tile and
rendered blank on every screen, because the tiles were vector and the decoder was
handed zero bytes.

So `integration_test/map_render_test.dart` mounts a real `SpdMap` on a real
device with real network and asserts Mapbox reports the style loaded. On the
emulator: style loaded, two markers and a route line created, ready in 23s.

Then the test was run again against a deliberately invalid token and **failed**,
which is the part that makes the pass mean something.

Note: CI has no emulator, so this suite is a local gate rather than a CI one. It
is held to the same format and analyze standard as the rest.

### Markers are drawn from the tokens, not shipped as assets

This SDK version has no view annotations, so a marker cannot be a Flutter widget
and has to be a bitmap. They are rendered at runtime on a canvas at device pixel
ratio and scaled back with `iconSize: 1 / dpr`, which keeps them sharp. Drawing
them instead of shipping PNGs keeps the palette as the single source of the
brand: change a token and the markers change with it.

The shape carries the meaning rather than the colour alone. A pickup is a
teardrop anchored at its point, so it indicates an exact spot; the rider is a
chevron in a disc, rotated by the annotation's `iconRotate` so a heading change
does not redraw the bitmap.

A rider's heading only updates from a fix that actually reports one. A stationary
GPS fix reports -1, and taking that literally snapped the marker to north every
time the rider stopped at a light.

### The basemap is brand tinted, and a silent failure mode is now caught

Mapbox **ignores a style configuration key it does not recognise**. It does not
throw. So a renamed or misspelled key leaves the basemap stock-looking while
every test that merely checks the style loads keeps passing.

The rewritten `geo_services.test.mjs` reads the configuration keys out of
`map.dart` and checks every one against the style's own published schema.
Verified by adding `colourRoads`, a British-spelling typo that Mapbox would
silently ignore: the suite failed. The style config call itself is also wrapped,
because a themed map is a nicety and a working map is not.

`lightPreset` follows the device clock, with narrow dawn and dusk windows rather
than a quarter of the day each, so night navigation is actually dark.

### Carried over deliberately

The affordance for a map that will not load survived the migration. A blank map
reads as "nothing here" rather than as broken, so a load error still says so on
screen.

The Mapbox SDK draws its own logo and attribution, which satisfies the
attribution requirement, so those ornaments stay on and only the scale bar and
compass are turned off.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean, tracked and new files both checked |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, 172 tests |
| rider app | format clean, analyze `--fatal-infos` clean, 165 tests |
| Android debug APK | both apps build, no downloads token anywhere |
| Device render test | passes on emulator, and fails on a bad token |
| Mapbox geo suite | 10 tests pass, including the schema check |

### Blocked: the Supabase project no longer resolves

The rest of the backend suite cannot run. `skmtoceyyutrfjzucxav.supabase.co`
returns **NXDOMAIN** while `supabase.co` resolves and the internet is otherwise
fine, and the management access token in `.env` is rejected as
`Invalid access token`.

That is consistent with the credential rotation this document has been asking for
since Slice 0, with the project having been deleted, or both. It is not caused by
any change in this slice: the Mapbox work needs no Supabase, and the 337 Flutter
tests still pass because they do not reach the network.

What it blocks: the 178 backend tests, the admin console against real data, the
R13 migrations, and any app flow past the map that needs auth or data.

---

## Slice R3: Mapbox Directions and the richer route model

OSRM is gone. Routing is one `driving-traffic` call to Mapbox Directions that
returns everything the navigation UI needs, because asking for geometry,
manoeuvres, voice and traffic separately would be four round trips per route on
connections where one is already slow.

`SPD_OSRM_URL` is retired and the OSRM instruction builder is deleted: it existed
only because OSRM returns a manoeuvre and a road name rather than a sentence, and
Mapbox sends the sentence.

### What the model gained

`RouteStep` now carries `maneuverType` and `maneuverModifier`, which is what
picks the arrow, plus `bannerPrimary` and `bannerSub` for the banner, a
`roadName`, an `exitNumber` for roundabouts, and `voiceCues`.

`GeoRoute` now carries `typicalDuration` and per segment `congestion`, and
derives `delay` from the two. That is what turns an ETA into "6 min slower than
usual" rather than a number that means nothing on its own. `delay` is null rather
than zero when there is no typical duration to compare against, because claiming
no delay would be a guess presented as a fact.

Two details that only matter once:

- **The plain announcement is used, not `ssmlAnnouncement`.** The SSML variant
  carries `<prosody>` tags, which a device text to speech engine reads out
  literally.
- **`hasCongestionData` exists because Accra mostly returns `unknown`.** A test
  route came back 125 `low` and 112 `unknown`. A route made entirely of unknown
  segments must not be drawn as though every segment had been measured and found
  clear, so the line falls back to the brand colour rather than a dead grey.

### Geocoding deliberately stayed on OpenStreetMap

Measured rather than assumed, on Accra:

| Query | Mapbox Search Box | Nominatim |
|---|---|---|
| "Accra Mall" | `Mallam`, a different suburb | Accra Mall, Airport Bypass |
| "KFC Osu" | `Osu`, the locality | KFC, Nii Kofi Aniefi Street |
| "37 Military Hospital" | **nothing** | 37 Military Hospital, Independence Avenue |
| "Achimota" | **nothing** | Achimota, Okaikwei North |

Mapbox reverse geocoding on an Accra point returns `Accra, Greater Accra, Ghana`
with no street. Its Search Box also has the thinnest free tier here at 500
sessions a month. So Mapbox draws and routes, OSM searches, and the seam stays
`SPD_NOMINATIM_URL` for moving to a managed OSM geocoder later.

This is also why the booking flow becomes pin first in a later slice. Ghana runs
on Ghana Post GPS codes precisely because street addressing is sparse, and the
schema already models that with `digital_address`, `landmark` and a PostGIS
point.

### The parser is a top level function on purpose

`parseMapboxRoute` is public rather than a private method so it can be tested
against a real response shape without faking `dart:io`'s `HttpClient`. Parsing is
where the risk is: every field in that response is optional, and a missing one
has to degrade rather than throw. The suite covers a response with no banner, no
voice, no congestion, no typical duration, an unroutable code, and an invented
manoeuvre type, and asserts each one degrades to something renderable.

### The navigation engine was not touched

`NavigationEngine` and `EtaEstimator` are unchanged, and their 24 tests still
pass untouched. That is the evidence that this was a change of route source
rather than of behaviour: snapping, the 45 m off route threshold over three
consecutive fixes, and the speed average weighted 0.7 to history all still work
exactly as they did against OSRM.

### The seed carried the old palette

`waste_types.accent_color` is the source both apps read a stream's tint from, so
the reference screen and the booking screen can never disagree. It still held the
original Figma pastels, so seeding would have put a near-white wash from a
retired palette back into the product while everything around it used the new
system. The four values are now the category roles from `design/tokens.json`,
with a comment saying why, so they are not "restored" later.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean across 321 tracked files |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, **180 tests** |
| rider app | format clean, analyze `--fatal-infos` clean, **173 tests** |
| Mapbox geo suite | 10 tests pass against the live API |

The live suite now asserts the one request really does return a typed manoeuvre,
a banner instruction, a voice announcement, `duration_typical` and a congestion
annotation. Any of those silently disappearing would quietly remove a feature
from the rider's screen, and nothing else would notice.

### Still blocked on the database

The Supabase project resolves again and the service role key works, so the schema
and functions are intact: `quote_pickup` answers with a real business error
rather than a missing function, and `estimate_duration_s` returns a value.

**The database is empty.** Every reference table reads back `[]`, and the
`pickup_flow` suite fails all 24 tests because there is no catalogue to price
against. Seeding is `npm run seed`, which drives the Supabase Management API, and
the `SUPABASE_ACCESS_TOKEN` in `.env` is rejected as `Invalid access token`.
There is no `psql` and no `pg` client here, so there is no second route to
running `seed.sql` as written.

---

## Slice R4: the floating liquid glass bottom bar

The bar was 64dp docked to the bottom edge with a hairline top border. It is now
a floating pill of blurred glass, inset 16dp from each side and sitting 12dp
above the safe area, with the raised action breaking its top edge.

That is not only decoration. The old bar was a border around the app; this one is
a layer above it, which is what lets a map, a hero image or a list run to the
bottom of the screen and read as continuous underneath.

### What was kept, because it was already right

The index mapping. The user app runs **five slots over four destinations**, since
the centre Book button opens a flow rather than being a place you return to, so
every slot after it is offset by one. Getting that wrong does not crash: it
quietly selects the neighbouring tab. It stays derived from the slot list, and
its tests pass untouched.

Also kept: the Material Symbols `FILL` variable axis animating 0 to 1 so the
glyph thickens rather than being swapped for a different icon, the selection
haptic, the 99+ badge cap with its screen reader label, and everything routing
through `SpdMotion.resolve` so reduce motion lands the bar in its final state.
The sliding pill moved from `easeOutBack` to the new `SpdMotion.spring`, which
overshoots without the heavy bounce.

### Three details that are easy to get wrong

**The shadow cannot be painted by the box that holds the translucent fill.** It
would be drawn behind a see-through surface and show through the thing it is
meant to lift off the page. It is painted by an outer box instead.

**The raised action is positioned from the slot geometry, not aligned.**
`Align` insets by the child's own width, which put a 56dp disc about 7dp off its
slot centre. The test caught exactly that, and it is why the placement is
computed from the slot index: it is exact, and it still works if the action ever
stops being the middle slot.

**The clearance is derived, not restated.** `extendBody` lets content paint under
the bar, so every tab adds `spdShellScrollPadding` to its scroll view or the last
row sits behind the bar. Now that the bar floats, that clearance is its height
*plus the gap beneath it*, and it reads both numbers off `SpdNavBar`'s own
constants. A hardcoded copy would drift the first time either changed.

### Verified on a device, because no widget test can see this

A `BackdropFilter` composited over a **platform view** is the combination most
likely to render badly on Android, and the view behind this bar on the booking
and tracking screens is Mapbox rendering into a texture. A widget test cannot
see it: the blur only does real work against a real GPU surface.

So the device suite mounts the bar over a live map, waits for the map to become
ready, then pumps twenty further frames and asserts no exception, because a
platform-view composite failure typically throws on a later frame rather than the
first. Both apps pass.

### Dead code removed

`SpdGlassBar` was defined in both apps and never used. `SpdGlassPanel` from the
new glass primitives supersedes it.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean across 321 tracked files |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, **186 tests** |
| rider app | format clean, analyze `--fatal-infos` clean, **179 tests** |
| Device suite, both apps | map renders, glass composites over it, no exceptions |
| backend | **179 tests, 179 pass, 0 skipped** |

Five new bar tests cover the reserved height coming from its own constants, a
bar with no action reserving no overhang, the side insets that make it float,
the backdrop filter being present at all, and the action both crossing the
pill's top edge and landing over its own slot.

### The database, restored and seeded

The project resolves again, the new management token works, and
`node scripts/migrate.mjs status` reports all 20 migrations applied with 0
pending. `npm run seed` then filled the catalogue.

One thing worth recording, because it nearly sent me the wrong way: reading the
catalogue back with the **publishable key returned `[]` even after a successful
seed**. That is correct behaviour, not a failure. Every catalogue policy is
`to authenticated`, so the anonymous role sees nothing. The service role, which
bypasses RLS, showed the rows immediately.

So an anonymous read is not evidence about whether data exists. The evidence that
the database really was unseeded earlier was the `pickup_flow` suite failing all
24 of its tests, because those run as real signed-in users.

The full suite is now green at 179 tests with nothing skipped, which means SMTP
and the auth rate limits survived the restore: three of those tests send genuine
confirmation emails and would skip otherwise.

---

## Slice R5, part one: first run onboarding

There was no onboarding at all. The app went splash, then straight to a sign in
form, which asks somebody to create an account before anything has said what
they would be creating it for.

Three slides now explain the service, and a fourth asks for location.

### The permission step is the point of it

An operating system permission prompt has no room to explain itself, and a
prompt with no context is the one people deny. On Android that denial is sticky,
and a customer who has denied location has to set a pickup point by dragging a
pin with no idea where they are.

So the reason comes first, in our own words, and the system prompt is only
reached by somebody who has already agreed to it. The refusal is offered as
plainly as the acceptance: **Not now** completes onboarding and moves on, because
declining is a decision rather than a reason to hold someone on a walkthrough,
and the booking flow works from a dragged pin without it.

Only location is primed. Notifications are not, because FCM push is not built,
and priming for a permission the app will not use would be asking for something
and then never using it.

### Where the flag lives, and why not in the cache

`LocalCache.clear()` runs on sign out, so that one person's data cannot sit on a
shared handset waiting for the next. "This device has seen the walkthrough" is a
fact about the device, not about anyone signed in, so putting it in the cache
would make the walkthrough reappear every time somebody signed out. It is stored
under its own preference key outside the cache prefix, and a test asserts it
survives a cache clear.

### The gate is now a pure function

The router's redirect grew a third condition, and it is the only place in the app
that decides what a signed out person may see. It is extracted as
`spdRouteGuard`, which made it testable exhaustively rather than through a widget
tree. That matters here specifically because rendering the real sign in page in a
test would need Supabase initialised, which proves nothing about routing.

The screen does not navigate itself: it sets the flag, the gate re-runs because
it watches it, and the gate decides where that lands. Same rule the auth gate has
always followed, and the reason the back stack stays explainable.

One case worth naming: someone signed in is redirected off the walkthrough even
if the flag is somehow unset. A restored session has plainly been through it, and
showing it to them would be a dead end, since there is nothing to sign out from
there.

### A real layout bug, caught by the test rather than by a device

The permission step overflowed the default test surface by 49 pixels, which on a
short phone is the explanation being cut off. The old screens were laid out
against a fixed 360x800 canvas, which is exactly the habit this rebuild is meant
to end.

Both page bodies now centre when there is room and scroll when there is not, and
a test pins it at 320x560 with text scaled to 1.3.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean across 321 tracked files |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, **203 tests** (was 186) |
| rider app | format clean, analyze `--fatal-infos` clean, 179 tests |
| backend | 179 tests, 179 pass, 0 skipped |

Seventeen new tests: the store persisting and surviving a cache clear, the
controller, nine cases of the route guard covering loading, first run, the
walkthrough not redirecting to itself, public routes, and a signed in person on
every pre-auth screen, plus the page advancing, skipping, declining, rendering
under reduce motion and fitting a small screen.

### Outstanding

Onboarding has not been looked at on a device. The emulator's package service
entered a state where every install fails with `Broken pipe` and `pm list
packages` returns nothing, surviving a kill, a relaunch and a cold boot, with
5.2 GB free so it is not disk. Device rendering of the map and of the glass bar
composited over it were both verified earlier in the session while it was
healthy. Visual confirmation of these screens is pending a working emulator.

---

## Slice R5, part two: the auth screens

### A bug that made sign in unusable, found by looking at it

`SpdAuthScaffold` put the hero photograph in the `Stack` as a **non-positioned**
child. A `Stack` sizes itself to its largest non-positioned child, so the whole
body collapsed to the height of the hero. The `Positioned.fill` scroll view
filled only that, and every control below was clipped off screen.

On a phone that meant the email field, the password field and the Sign In button
simply were not there, and the page did not scroll to reach them. Sign in was
unusable.

Two things let it survive:

1. **`findsOneWidget` does not mean visible.** The form was in the widget tree
   the whole time, so every existing assertion passed. A finder locates widgets
   regardless of whether they are clipped out of the viewport.
2. It was pre-existing, and the first device screenshot of the rebuilt page made
   it obvious in a second.

Fixed by positioning the hero and giving the stack `StackFit.expand`. The tests
now measure the viewport instead of the tree: one asserts the scroll area is
most of the screen rather than roughly the hero height, another that the first
field's bottom edge is inside the screen. Both were run against the old code and
fail on it.

### The scaffold is proportional now, not traced

The old one carried its Figma frame's numbers literally, down to `top: -38`,
`left: -39`, `height: 890`, a fixed 309dp hero and a 99dp corner on one side
only. That is correct on exactly one screen size.

The hero is now a fraction of the screen with a floor and a ceiling, so it is
neither a stripe on a short phone nor half a tablet. The scrim is a gradient into
the background colour rather than a flat translucent panel, so there is no seam
where the photo ends. The content is width capped at 460 and centred, because a
login form stretched across a tablet is a form nobody can read, and it starts
below the busiest part of the artwork rather than on top of someone's face.

### The primary button was never the brand colour

`SpdPrimaryButton` hardcoded a near-white fill and a dark label, overriding the
theme's own button style. The most important control on every screen looked like
a neutral chip. It now takes `primary` and `primaryText` from the palette, and
its disabled state is a flat muted fill rather than a faded brand colour, which
otherwise reads as "brand colour, slightly broken".

The whole shared widget library went with it: **zero** dark-only token
references remain in `widgets.dart`, so every shared control follows the theme.

### Onboarding artwork

The raster assets were dropped from the slides. They are dark glyphs drawn for a
light background, and cover-cropping one into a circle produced a muddy
silhouette with almost no contrast against its own fill. The slides use Material
Symbols instead: already in the design system, scale to any screen without a
second asset, take the palette, and cannot be cropped wrongly.

### Verified on a device

Walked on the emulator: onboarding slides, the permission step, declining it,
and landing on sign in with the whole form present and the brand green button.
Screenshots at each step.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean across 321 tracked files |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, **210 tests** |
| rider app | format clean, analyze `--fatal-infos` clean, **186 tests** |
| backend | 179 tests, 179 pass, 0 skipped |
| Device walkthrough | onboarding to sign in, rendering correctly |

The rider app's auth screens were byte-identical copies apart from the package
name, so they were replaced from the rebuilt versions rather than patched twice,
with the one line of rider-specific copy adjusted.

---

## Slice R6: every screen is theme aware

**454 colour references across 32 files** moved from the dark-only `SpdColors`
constants onto `context.spd`, which resolves the active theme. Three retired
names were mapped to roles on the way: `neutral850` and `neutral800` to
`surface`, `neutral700` to `borderStrong`.

Both apps now have **zero** dark-only references outside the generated token file
and the `WasteStream` enum, which has to be const and therefore names the dark
role deliberately.

### How it was done, and the two things that had to be fixed by hand

The replacement itself is mechanical, but a `const` constructor cannot hold a
value read from a context, so it produced about 130 `invalid_constant` errors.
Rather than strip `const` everywhere, which would have traded one lint for
another, a small script ran the analyzer, removed the single enclosing `const`
for each reported error and repeated. Eight sweeps per app, converging to zero.

Two kinds of site genuinely could not take a context and were rewritten rather
than patched:

- **Getters on widgets.** `_statusColor` on the pickup card and `_mark` on the
  notification card are plain getters with no `BuildContext`. They take an
  `SpdPalette` parameter now.
- **`main()`.** The system navigation bar colour is set before any widget
  exists, so it names `SpdPalette.dark` directly, which is what the app is
  pinned to anyway.

### A real bug the migration exposed

`BootstrapFailurePage` builds its own `MaterialApp(theme: SpdTheme.dark)` and
then read `context.spd` from the context **above** it. `Theme.of` there returns
the default light theme, so the failure screen resolved the light palette: near
white surfaces with near white text, on the one screen a user sees when nothing
else works.

It was caught by an existing test that asserts the page uses the app theme
rather than a bare Material default, which is exactly what that test was written
for. The page now names `SpdPalette.dark` directly, with a comment saying why,
since it installs the theme rather than inheriting one.

### The native splash no longer jumps

The splash and adaptive icon backgrounds were still `#111111` from the retired
palette, so launching produced a visible colour step into the app's `#0a0d0c`.
Both now read the authored background token, regenerated through
`flutter_native_splash` and `flutter_launcher_icons`, and no retired colour
remains anywhere in either app's Android resources.

### Verification

| Check | Result |
|---|---|
| Banned characters | clean across 321 tracked files |
| `sync-core --check` | core identical, 20 files |
| user app | format clean, analyze `--fatal-infos` clean, 210 tests |
| rider app | format clean, analyze `--fatal-infos` clean, 186 tests |

---

## Slice R13: migrations the console needed

`0021_admin_reach.sql`. Four things the database already almost supported.

**Live tracking was invisible to operations.** `pickup_routes` and
`trip_progress` were participants-only, so nobody running the service could see
where a rider was without querying the database by hand. Admin read added, and a
test asserts an uninvolved customer still gets nothing, because trip progress is
location data about a named person's home.

**Support could not read the conversation it was asked about.** `messages` had
no admin clause, so a report that the rider never replied could not be checked.
Read only: an administrator can look, and still cannot post into a job
conversation pretending to be either side. That is asserted too.

**Two rider states were unreachable.** `rider_status` has `in_review` and
`suspended`; `review_rider` only ever wrote approved or rejected. So a rider
being checked looked identical to one nobody had opened, and taking an approved
rider off the road could only be done by "rejecting" them, which reads as the
application having failed.

`set_rider_status` is a **new function rather than another signature on
`review_rider`**. Overloading is what broke booking in 0019: `create or replace`
matches on signature, so a new parameter list adds a second function instead of
replacing the first, and PostgREST then refuses to call either. 0020 added a
guard against exactly that. Verified afterwards that `review_rider` still has
precisely one signature.

It also fixes two things that would have been easy to miss: a suspended rider is
forced offline, or they keep being offered jobs; and a reason is cleared when a
rider is approved, instead of leaving the note explaining a past suspension
attached to an active account.

**`content_pages.version` never changed.** The column exists so an app can tell
that legal copy was rewritten and ask for re-acceptance, and the console's own
edit button documents that behaviour. Nothing incremented it, so it had been 1
since the row was created and re-acceptance could never fire. A trigger now
bumps it **only when the body actually changes**, so fixing a typo in a title
does not ask every user to agree to the terms again. Both halves are asserted.

### Verification

| Check | Result |
|---|---|
| Migration status | 21 applied, 0 pending |
| `review_rider` signatures | exactly one, no overload |
| backend suite | **192 tests, 192 pass, 0 skipped** (was 179) |

13 new tests, each asserting both sides: what an administrator may now do, and
that a customer, an uninvolved user and the rider themselves still cannot.

---

## Slice R14: the console gets a design system

### Three `window.prompt` calls are gone

They collected the reason a rider was rejected, the resolution text the reporter
reads, and **every price edit**. A browser prompt cannot be labelled, cannot say
what unit a number is in, cannot validate, is unstyled, and is blocked outright
in some browsers.

They are replaced by a `<dialog>`-based `PromptDialog`, which uses the native
element so the browser supplies the focus trap, backdrop and Escape handling
rather than this reimplementing them badly. Required fields are enforced, so a
rejection with no reason and a resolution with no text are no longer possible.

One React detail worth recording: the dialog resets its field when it opens, and
doing that in an effect renders the stale value first and then renders again.
The lint catches it, and it is done during render instead.

### The console was dark-only by hardcoding, not by choice

Components carried `border-white/10`, `bg-white/10`, `hover:bg-white/5`,
`rounded-[15px]` and literal `bg-white` buttons, which is why the light theme
that has existed in `tokens.css` all along was unreachable. Those are now
semantic token classes across **every** file, and the `html { color-scheme }`
pin is gone.

### Gaps closed while in here

- **No active navigation state.** An operator deep in a section had nothing on
  screen saying which one they were in. The nav is now a client component using
  `usePathname`, with icons, and a detail route keeps its section lit.
- **No way to sign out on a phone.** The control lived in a footer marked
  `hidden lg:block`.
- **No error, loading or not-found boundaries at all.** A throw in a server
  component rendered a framework stack trace. Every page is `force-dynamic` and
  queries on render, so without a loading state the previous page just sat there.

### New operations that the database already allowed

| Action | Why it was impossible |
|---|---|
| Suspend or restore a user | `is_active` was displayed and not editable. The single largest user-management gap |
| Reject a payout | The status and reason column both existed with nothing able to write them |
| Close an issue | `closed` existed in the enum and nothing could set it |
| Mark a rider in review, or suspend one | Covered by R13 |
| Edit `app_settings` | A new `/settings` page. Eight keys, including the commission that sets what every rider is paid, were reachable only by writing SQL |
| Quote an event plan | The sharpest hole in the console |

Two of those deserve a note. The settings editor shows the commission as a
**percentage** and converts, because storing 0.2 and asking for a new value
invites someone to type 20 and quadruple what the platform keeps. And suspending
yourself is refused, since it would lock you out of a console only an admin can
re-enter.

Event quoting was the worst of them: the database has a guard trigger written
specifically to reserve `quoted_price` and `admin_notes` for administrators, an
`event_quote` email template sits built and unused, and the screen rendered the
words "Not quoted" with no way to quote. Every event enquiry was a dead end.
Quoting now moves the request to `quoted` and leaves confirming as a separate
step, so the record never claims an agreement that has not happened.

### Verification

| Check | Result |
|---|---|
| admin | typecheck clean, lint clean, 6 tests, production build succeeds |
| Routes | `/settings` serves; every protected route 307s to `/sign-in?next=` |
| `window.prompt` | zero remaining |
| Hardcoded white alphas and literal radii | zero remaining |
| Banned characters | clean across 321 tracked files |

### Still to do in the console

Pickup detail with cancel and reassign, rider detail showing the identity
documents an approval is based on, a subscriptions module, the rider earnings
breakdown behind a payout, catalogue create and delete, a notification
broadcast, the audit log with its `before`/`after` diffs, pagination and export,
and the live dispatch map, which the R13 migration unblocked.

---

## One provider for the whole map stack

Per your instruction, geocoding moved to Mapbox as well, so tiles, routing,
turn by turn and search now come from one service and `SPD_NOMINATIM_URL` is
retired. No OpenStreetMap endpoint is called from either app any more.

**What that costs, recorded plainly rather than discovered later.** Mapbox
routes Accra well, with real street names and live traffic. Its search is
thinner here than in most of the world: measured side by side, "Accra Mall"
returns the suburb of Mallam, "KFC Osu" returns the locality Osu, and
"Achimota", a major Accra suburb, returns nothing. A reverse lookup on a point
in Accra resolves to the city, not the street.

That is survivable because of how the address flow is built rather than by
accident. Ghana runs on landmarks and Ghana Post GPS codes rather than street
addressing, so an address is set by placing a pin and confirming it, with search
as an assist and a landmark field the rider actually navigates by. The schema
already models exactly that. If search quality becomes a problem, the seam is
`GeoService.search` alone.

`proximity` is now always sent, and matters more here than usual: without it a
short query is resolved globally and "Labone" can land on another continent. A
test asserts every result carries Ghana as its country.

---

## Slice R12: rider turn by turn

### The view

Pitched to 55 degrees, turned to face the rider's heading, with 3D buildings on.
A flat overhead map gives no sense of what is coming, which is the whole
difficulty of navigating by phone at speed.

The camera follows, and **stops following the moment the map is panned**.
Without that the view is yanked back under the rider's finger on every fix,
which makes looking ahead impossible. A control brings it back.

### The route line shows where the traffic is

`SpdMapLine` now takes per segment congestion and the map splits it into runs of
a single level, so a hold-up is visible rather than implied. Adjacent runs share
a point, or the line is drawn with a gap at every colour change.

`unknown` draws in the **brand colour**, not grey. Most of Accra comes back
unknown, and a road nobody has data for is not a road known to be clear; it is
certainly not a road that should look broken.

### The banner

The arrow comes from the manoeuvre type **and** modifier together, because a
`turn` with `left` and a `roundabout` with `left` are different instructions and
must not share a glyph. Anything unrecognised falls through to a straight arrow
rather than an error glyph: a plausible arrow with the written instruction under
it serves a rider glancing down better than a question mark.

Distance is phrased as an instruction rather than a measurement. Under 20 m it
says "Now", below a kilometre it rounds to the nearest ten, because "in 237
metres" is a precision nobody can act on.

Off route and rerouting are states the banner owns, because silence in either
case looks exactly like working.

### Voice guidance

Mapbox returns each cue with the distance into the step at which it should be
said, so the work is deciding when a cue is due, not what to say. Two rules stop
it becoming noise, and both exist because the obvious implementation gets them
wrong:

- **A cue is spoken once.** Progress along a step is not monotonic: a fix can
  jitter backwards a few metres, and without a guard the same "turn left" is
  announced repeatedly while the rider sits at a light.
- **A new step clears the history**, or a route with two identical cues, which
  is common on a long road, says the second one silently.

The plain announcement is used rather than `ssmlAnnouncement`, whose prosody
tags a device engine reads out literally. A device with no speech engine falls
back to silence rather than taking navigation down, and that is asserted.

`flutter_tts` is a rider-only dependency, so `VoiceGuidance` lives in the rider
feature rather than `lib/core`, which has to compile unchanged in both apps.

### Verification

| Check | Result |
|---|---|
| user app | format clean, analyze `--fatal-infos` clean, 210 tests |
| rider app | format clean, analyze `--fatal-infos` clean, **195 tests** (was 186) |
| backend | 192 tests, 192 pass, 0 skipped |
| admin | typecheck, lint, tests, production build all clean |
| Device suite | 3 tests pass, including the tilted 3D view with traffic runs |
| Banned characters | clean across 321 tracked files |

Nine new tests: the icon mapping keeping turns and roundabouts distinct,
distance phrasing, and five on voice guidance covering speak-once, not speaking
early, repeating across a step boundary, muting, and a missing speech engine.

The device suite is what proves the view renders: a pitched camera with 3D
buildings and a route split into several annotations is exactly the combination
that fails on real hardware and passes in a widget test.

---

## Two defects you found on the sign up screen

### The legal links could not be read, and that is a consent problem

Tapping "Accept Legal and Terms" or "Security and Privacy Policy" opened a page
reading "That page is not available yet".

The slugs existed, were published, and were addressed to everyone. The policy
was the problem: `content_pages_read_published` is granted **`to authenticated`**,
and the sign up screen is the one place in the product where the reader does not
yet have an account. An anonymous request returned an empty set, and the screen
reported that as missing content.

So the screen asked somebody to agree to terms they were not permitted to read
until after they had agreed to them. That is not only awkward interface design;
it is not a defensible consent flow.

`0022_public_legal_pages.sql` adds an anonymous read, scoped deliberately:
published pages addressed to everyone only. `rider_guide` carries audience
`rider` and stays behind sign in, unpublished drafts stay hidden, and the
existing authenticated policy still handles audience matching and the admin view
of drafts. All three are asserted.

Verified on the device: the link now opens Legal and Terms with its real text.

### The form was drawn over the artwork

The sign up and forgot password screens still carried their traced geometry,
`horizontal: 38` and a `SizedBox(height: 57)`, and their content began inside
the hero. The username field sat across the illustration.

`SpdAuthScaffold` gained `contentOffsetFactor`. Below 1 the content overlaps the
artwork, which is what sign in wants, because it leads with a wordmark sitting
over the photograph. A form-first page passes 1.05 so the first field clears the
hero entirely. Both pages also moved onto the spacing scale and the type ramp
rather than their pixel constants.

### Verification

| Check | Result |
|---|---|
| user app | format clean, analyze `--fatal-infos` clean, 210 tests |
| rider app | format clean, analyze `--fatal-infos` clean, 195 tests |
| backend | **195 tests, 195 pass, 0 skipped** |
| Device | legal link opens real content; sign up form clears the artwork |
| Banned characters | clean across 321 tracked files |

---

## Slice R7: the booking address becomes pin first

`PinPickerPage` replaces the search-first sheet. The pin never moves; the map
moves under it, which makes a precise point reachable with one thumb and removes
any need to tap an exact pixel.

The reason is the market rather than taste, and it is the same reason recorded
when geocoding moved to Mapbox: a query for a well known Accra landmark can
return the surrounding suburb, and some return nothing. A flow that depends on
search finding your street fails here.

Three values come out of it and they do different jobs. The **coordinate** is
what the rider is routed to. The **label** from reverse geocoding is a coarse
confirmation that the pin is in the right area. The **landmark** is what the
rider actually looks for on arrival, and it is the thing a customer here is best
placed to give. `saveAddress` has always accepted a landmark and nothing ever
collected one; it does now, and it names the address when given.

Reverse geocoding is debounced rather than run per camera frame, which would be
one request per pixel of pan. A failed lookup is not a failed pin: the
coordinate already stands on its own, so the point stays usable with a plain
label.

---

## Every pickup was drawn at the same point, and had been all along

Found while building the dispatch map, by asking what PostgREST actually returns
for a geography column rather than assuming.

It returns **EWKB hex**: `0101000020E6100000625D26D41DD5C8BF144D56FB2A571640`.

`Address.parsePoint` handled two shapes, GeoJSON and WKT text, and neither
matches that. So it returned null on every real row and the caller fell through
to its default:

    position: parsePoint(row['location']) ?? const LatLng(5.556, -0.1969)

That default is Accra. Decoded properly, the row above is 5.585125, -0.194004,
roughly **three kilometres away**.

So every pickup in a customer's list, on the tracking map, and in a rider's job
detail was being shown at one hardcoded point rather than where it was. The
rider app would have navigated to it.

### Why nothing caught it

`pickup_parse_test.dart` asserts `'SRID=4326;POINT(-0.187 5.6037)'`, which is the
EWKT the app **writes** through `toEwkt`. It never asserted what the server
**reads back**. The test and the writer agreed with each other perfectly, and
both disagreed with Postgres.

This is the same shape of failure as the blank map: a check that confirms our
own copy of a value rather than the real one. The new tests use a hex string
taken out of the live database, with a comment saying why it is not constructed.

### The fix

`parsePoint` now decodes EWKB hex as well, and refuses rubbish rather than
inventing a position: a wrong coordinate is worse than a missing one, because
the caller can leave a marker off the map but cannot tell that a plausible one
is wrong. Truncated input, odd length, non-hex, a non-point geometry and
out-of-range degrees all return null.

The live tracking path was unaffected: `pickup_tracking` returns `rider_lat` and
`rider_lng` as plain numbers.

Confirmed the new test fails against the old parser before fixing it.

---

## Slice R19: dispatch

The console has never had a map. Pickups were a filterable table, which answers
"what is outstanding" and cannot answer "is anybody near Dansoman", which is the
question dispatch actually asks. It needed migration 0021 first: `trip_progress`
and `pickup_routes` were participants-only, so nobody running the service could
see a rider's position at all.

`/dispatch` shows live jobs and approved riders on a Mapbox map, with counts for
jobs waiting on a rider and riders online. The admin decodes the same EWKB the
apps do, through one shared `parsePoint` with its own tests, rather than a
second implementation to keep right.

A row whose point will not decode is **left off the map** and counted in a "no
position" tile, rather than placed at a default. Putting it somewhere real and
wrong is what the bug above did for months.

### Also in this slice

The booking flow now opens `PinPickerPage`. With nothing saved it goes straight
to the map, since a sheet whose only option is "set one" is a tap in the way.
The old sheet became a chooser, and the search field and save form that used to
live in it are gone: everything about placing a point belongs on a map, and
keeping half of it in a sheet meant a customer could save an address they had
never seen on one.

### Verification

| Check | Result |
|---|---|
| user app | analyze `--fatal-infos` clean, **214 tests** |
| rider app | analyze `--fatal-infos` clean, **199 tests** |
| admin | typecheck, lint, **10 tests**, production build |
| Routes | `/dispatch` and `/settings` serve and gate correctly |
| Banned characters | clean across 321 tracked files |

---

## Slices R15 to R18: the console gets the rest of its CRUD

The console could list almost everything and change almost nothing. The gaps
were not evenly spread: a few of them meant an operator had to open SQL to run
the business, and two of them meant a decision was being made without the
evidence it was supposed to rest on.

### The ones that were doing real damage

| Gap | What it meant in practice |
|---|---|
| Rider documents never rendered | `id_document_path` and `licence_document_path` sat in a private bucket readable only by the uploader and an administrator. Nothing read them. So every rider approval was made without anybody looking at the identity document the approval exists to check |
| Payouts had nothing behind them | A payout showed an amount. Which jobs it covered was invisible, so approving one meant trusting a number nobody could check |
| `app_settings` had no editor | `rider_commission_rate` and `search_radius_metres` are what the service runs on, and both were editable only by SQL |
| Event plans could not be quoted | A guard trigger reserves `quoted_price` for admins, an `event_quote` email template was built and unused, and the page rendered "Not quoted" with no way to quote |
| `is_active` was displayed, not togglable | The largest user management gap: a customer could be seen but not suspended |
| No subscriptions module at all | `past_due` and `expired` existed with nothing able to act on them |
| Catalogue rows allowed one numeric edit | So a fifth waste stream, a new bin size or a new plan could not be added from the console |

### What was built

Nineteen new files. `/pickups/[id]` and `/riders/[id]` detail routes,
`/subscriptions`, `/audit`, `/broadcast`, `/settings`, plus catalogue create and
retire, user suspension, event quoting, rider documents behind short lived
signed URLs, and the audit log's `before`/`after` jsonb rendered as a field by
field diff rather than two blobs.

Three decisions worth recording:

**Deactivate is offered before delete.** Catalogue tables are referenced by
pickups with `on delete restrict`, so a row that has ever been booked cannot be
deleted and should not be. Setting `is_active` false hides it from both apps and
leaves every historical booking intact and priced. Delete is still there, and
when the database refuses it the message says to deactivate instead.

**Documents are signed for two minutes.** Long enough to look at, not long
enough to be a link worth passing on. Rendering them inline would put a long
lived URL to a copy of somebody's ID in the page source.

**Role elevation stayed in the CLI.** Admin listing and `is_active`
deactivation are in the console. Granting the admin role is not, because the
documented threat model puts it in `scripts/admin.mjs` deliberately, and the
console runs every query as the signed-in operator.

### Every `window.prompt` is gone

There were three: the rider rejection reason, the issue resolution note and
every price edit. They are now dialogs built on the native `<dialog>` element,
which gets focus trapping and Escape handling without a library.


---

## Money can now be collected

This was flagged in the plan under "flagged, not silently absorbed" and it was
the most serious functional gap in the system: **nothing in the repository could
mark a charge as received.**

`settle_payment` is revoked from PUBLIC and granted only to `service_role`, and
the function re-checks `is_privileged()` on top of that. Its intended caller is
a payment provider Edge Function. There was no `supabase/functions/` directory.
`PAYMENT_PROVIDER` was `stub` and `PAYSTACK_SECRET_KEY` was empty.

The customer flow was already complete and correct. The confirm sheet waits on
the payment row over Realtime rather than closing optimistically, which is the
right design. It simply waited forever, because nothing on earth was going to
settle that row. To a customer that reads as a payment in progress.

### What was built

`starpoint_backend/supabase/functions/payments/`, deployed and ACTIVE:

| Route | Who calls it | What guards it |
|---|---|---|
| `POST /payments/initialize` | the app, with the customer's own token | reads the payment **as the caller**, so row level security decides whether it is theirs |
| `POST /payments/webhook` | the provider, with no token at all | HMAC SHA512 of the raw body against `PAYSTACK_SECRET_KEY` |

`verify_jwt` is off, because a provider holds no Supabase token. That makes the
webhook the only public unauthenticated entry point in the whole system, and the
one that says money arrived, so the signature check is the most load bearing
line of code in the repository.

### The decisions

**The deciding half has no Deno and no Supabase import.** `webhook_core.mjs` is
plain JavaScript that runs unchanged in the Edge runtime and in `node --test`.
`handleWebhook` takes `settle` as an argument rather than reaching for a client.
A security gate that only runs where the test suite cannot reach it is a gate
nobody has ever seen work. `index.ts` is transport, environment and two clients,
and deliberately holds nothing worth testing.

**The signature is compared in constant time.** A plain `===` returns on the
first differing byte, which leaks the expected signature to anybody willing to
measure.

**An absent secret refuses everything.** Today `PAYSTACK_SECRET_KEY` is empty.
The one failure mode worse than refusing valid webhooks would be an empty secret
turning this into an endpoint that accepts an empty signature.

**An event we do not act on is acknowledged, not failed.** Returning a non-2xx
for `transfer.success` makes the provider retry it for hours and eventually
disable the endpoint, taking `charge.success` with it. A **settlement** error
does return 500, because settlement is idempotent so a retry cannot double pay,
and a dropped success is the worse outcome.

**Starting a charge with no provider configured answers 503 and says so.** The
app shows the function's own sentence: "Payments are not switched on yet.
Nothing has been charged." Mapping that through `mapSupabaseError` is new, so
`FunctionException` now becomes a `Failure` with the function's message, and a
body that is not our shape never reaches a user.

### A bug found while writing the tests

`minorUnits(null)` returned 0. `Number(null)` is 0, and so is `Number('')`, so a
missing amount would have been sent to the provider as a zero charge rather than
stopping. It now refuses anything that is not a positive numeric string or
number, and `initialize` checks the amount before reaching it.

### Deployment, since there is no Supabase CLI here

Migrations already go up through the Management API, so functions do too:
`scripts/functions.mjs` with `list`, `deploy <slug>` and `secrets`. `secrets`
skips empty values rather than writing an empty `PAYSTACK_SECRET_KEY`, which on
the project would be indistinguishable from a configured blank one.

```
npm run functions:deploy      # payments, version 1, ACTIVE
npm run functions:list
npm run functions:secrets     # once Paystack keys are in .env
```

### What is still needed from you

Paystack keys. Put them in `.env`, run `npm run functions:secrets`, then point
the Paystack dashboard webhook at
`<SUPABASE_URL>/functions/v1/payments/webhook`. The path is real and tested end
to end; only the provider account is missing.

### Verification

| Check | Result |
|---|---|
| New webhook tests | **29**, including 6 against the deployed URL |
| Backend suite | **224 tests**, 0 failures, 0 skipped |
| Signature gate proven | made `signatureMatches` return `true`: **6 tests failed**, including a real payment row moving to paid. Restored, green again |
| Forged webhook against the live function | 401, and the real payment row stayed `processing` |
| Someone else's payment through `initialize` | 404, decided by row level security, not by a hand written check |
| Replayed delivery | `paid_at` unchanged |
| user app | analyze `--fatal-infos` clean, **218 tests** |
| rider app | analyze `--fatal-infos` clean, **199 tests** |
| `sync-core --check` | matches, 21 files |
| Banned characters | clean across **373 tracked files** |


---

## Slices R10 and R11: a rider can now actually apply

Both ends of rider verification were missing, and they were missing in a way
that hid each other.

`register_as_rider` has been in the database since migration 0007, granted to
`authenticated`, with backend tests covering it. The `rider-documents` bucket
and its four policies have been there since 0009. `rider_profiles` has carried
`id_document_path` and `licence_document_path` since 0003.

**Nothing in either app had ever written to any of it.** The rider app's
dashboard showed a card reading "Apply to ride. Submit your vehicle and licence
details to start accepting jobs" with no form, no button and nowhere to go. The
only way to become a rider was for somebody to insert the row by hand. And the
console, until this phase, never rendered the document paths, so the few riders
who did exist were approved without anybody looking at an identity document.

### What was built

`/apply`: vehicle type, registration, licence number and both documents, with
the application prefilled from whatever was sent before.

| Decision | Why |
|---|---|
| Documents upload as they are chosen, not at the end | A rider on a Ghanaian mobile connection photographing two documents is exactly where one upload fails. Losing the other one and the form with it is what makes people give up |
| A fixed object name per document, with upsert | Retaking a blurred photograph leaves one file, not a pile an administrator then has to choose between. Proven by a test that lists the folder after a replace and asserts one object |
| The column is written, not just the file | An uploaded document nothing points at is invisible to the console reviewing it |
| An approved rider cannot edit the form | Editing the vehicle details after approval changes the basis of a decision already made. A rejected one can correct and resubmit, which is the point of being told why |
| "Documents needed" is a different sentence from "Awaiting review" | An application with no documents is not waiting on us. Telling a rider it is leaves them waiting for a decision nobody can make |

This was the first storage write anywhere in the project, so the bucket's path
convention got its own test file. It decides ownership from the first path
segment with no lookup table, which is only safe if the policy is really
enforced, and these are photographs of people's ID cards.

### Three defects in the jobs feed, found while wiring it up

1. **A back arrow on a tab root.** The Jobs tab's app bar had a leading button
   calling `context.pop()`. There is nothing beneath a tab root to pop.
2. **The last job card sat under the floating navigation bar.** R4 made the bar
   float and every tab screen was supposed to take `spdShellScrollPadding`.
   This one did not, so the bottom card's Accept button was behind the bar.
3. **Two more dead ends.** The empty feed said "Apply to ride. Submit your
   vehicle and licence details" and "Not approved yet" with nowhere to act, the
   same dead end as the dashboard card.

Found a fourth while fixing those: the dashboard and the feed now distinguish
"waiting on us" from "waiting on you", which needs the two document columns, and
`riderProfileProvider` did not select them. Left alone it would have told every
rider their documents were missing.

### Verification

| Check | Result |
|---|---|
| Rider application tests | **16 new**, covering validation, locking, prefill and the model |
| Rider document tests | **15 new**, against the real bucket and real policies |
| Another rider reading a document | refused. A customer too. Only the owner and an admin |
| A rider deleting their own document | refused, deliberately: an application under review must not be withdrawable |
| Setting a path plus `status: approved` in one write | refused by the guard trigger, which is what makes allowing the path write safe |
| rider app | analyze `--fatal-infos` clean, **215 tests** |
| user app | analyze `--fatal-infos` clean, **218 tests** |
| backend | **239 tests**, 0 failures, 0 skipped |
| admin | typecheck, lint, 10 tests, production build |
| `sync-core --check` | matches, 21 files |
| Banned characters | clean across **378 tracked files** |

### Not done

The on-device walkthrough of this flow. Everything above is machine verified,
including against the live project, but picking a photograph is a platform
interaction and no automated check here covers it.

---

## Device feedback: a rider could not accept a job, and was never told there was one

Six screenshots, three complaints. Two of them turned out to be the same bug,
and it was a serious one.

### The rider could not accept any job, on any device, ever

The feed rendered the price one character per line down the left of the card
with no Accept button anywhere. The cause:

```dart
SizedBox(height: 44, child: FilledButton(...))   // inside a Row
```

A `Row` lays its non flexible children out with an unbounded width, and a
`SizedBox` carrying only a height passes that straight to its child, so the
button was asked to lay out at infinite width. Debug builds assert. Release
builds strip the assert, lay the button out at infinity, paint nothing, and
leave the `Expanded` beside it with no room, which is the vertical price.

This was not a large screen problem or a text scale problem. It was
unconditional, on every device, from the day the card was written. It survived
because **no test had ever rendered that screen**, which is also why the fix
began by writing one that fails.

Rebuilt as a public `JobCard`: a waste stream stripe, a footer that drops the
button onto its own full width row below about 260dp, and `SpdFittedLabel` on
the price so it shrinks instead of wrapping. Twelve tests across five screen
sizes, from 320dp at 1.3 text scale to 480dp at 0.85.

The other half of that complaint, "clicking nearby jobs does nothing", was the
same bug seen from the dashboard: the tap worked and landed on a screen with no
usable action on it. A new router test proves `context.go` from the dashboard
really does switch to the Jobs branch.

### Riders were never told a job existed

There was no mechanism at all. A pickup was created, it sat in the pool, and
the only way a rider learned about it was to open the Jobs tab and pull to
refresh. `flutter_local_notifications` had been a dependency since the first
rider build and nothing ever called it.

Migration 0023 adds a `job_offer` category, an `offer_pickup_to_riders`
function and two triggers.

| Decision | Why |
|---|---|
| Matching reuses the `nearby_pickups` rules exactly | An offer for a job the feed then refuses to show teaches a rider to ignore offers, which is worse than never sending one. A test compares the two directly |
| The offer carries the whole card in its `data` | A round trip on arrival means a blank sheet on a weak connection, during the few seconds the rider is deciding |
| Offers are withdrawn the moment somebody claims | Every other rider's offer is a lie at that point. The rider who took it keeps theirs, so their list still explains how they got the job |
| A unique index on (rider, pickup) | A job can return to the pool more than once. Without it a rider collects a pile of identical offers and the badge stops meaning anything |

On the app side a `JobOfferHost` wraps the whole tab shell, so an offer arrives
wherever the rider is. It rings a max importance notification and shows a sheet
with the job and a 25 second ring. The limit is worth writing down: the offer
arrives over the Realtime socket the app holds open, so with the app killed by
the system there is no socket and no alert. Closing that needs FCM and a server
key, which is separate work.

Migration 0024 then gave `nearby_pickups` coordinates. It returned a distance
and nothing positional, so the app could say a job was 10.8km away and could
not show which direction that was.

### The bottom bar felt loose

It animated the pill with `AnimatedPositioned` on an overshooting spring while
each slot ran its own `TweenAnimationBuilder` on `easeInOutCubic`. Four or five
independent animations started on every tap, they disagreed about where they
were halfway through because the two curves do, and the pill moved by changing
`left`, which relayouts the row every frame directly above a `BackdropFilter`.

Now one animated value drives the pill, every icon fill, every colour and the
selected icon's lift, on one curve, and the pill moves by transform inside a
`RepaintBoundary`. The ink ripple became a short squeeze, because a ripple
spreading across translucent glass reads as a smear. Four tests, including one
that pins that the row does not relayout while the pill travels, and one that
pins the pill crossing the middle tab rather than jumping it.

### The map was a flat grey sheet

`theme: 'monochrome'`, which strips the basemap of every distinction it draws,
and then every colour override pointed at an interface grey: `colorWater` was
`surfaceSunken`, `colorLand` was `background`, `colorGreenspace` was
`surfaceRaised`. Those are card colours. Points of interest were off entirely
and `show3d` defaulted to false, so only turn by turn ever had depth.

The map now has its own tokens in both themes, and `theme: 'default'` with 3D
buildings and landmarks on by default, POI labels at density 2 and pedestrian
paths shown. In Accra an address is given as "opposite the blue kiosk", so the
filling station on the corner is what makes a pin mean anything.

The configuration is sent in two batches, because one unknown key makes the SDK
reject the whole map it is given: an unsupported extra would otherwise cost
every colour too and look like the tinting was never written.

`geo_services.test.mjs` already checked every key the app sets against the live
Mapbox style schema, and it caught the refactor immediately. Its extractor now
reads both batches, and all the new keys validate.

### The pin was behind the sheet it was asking about

On the pin picker the marker sat at the screen centre while the confirm card
covered the lower half, so a customer confirmed a point they had never seen.
`SpdMap` gained camera padding, and the card's height is measured rather than
guessed, since it grows with the text scale and with an error message.

### Also in this round

- The rider settings page used a fixed 40dp bottom padding under a floating bar
  that needs about 125, so the sign out button was cut in half and unreachable.
- "Waiting for a rider" rendered as "Waiting fo..." beside a full length
  `SPD-CDCF80`, because the status had `TextOverflow.ellipsis` while the
  reference shrank to fit. The status is the only part of that row anybody
  reads, so it is now the one that shrinks and the lookup code that yields. The
  test keeps the old shape alongside, so it proves the fix rather than proving
  the screen is wide.
- The rider dashboard opens on a map of where the work is, with the two nearest
  jobs takeable from the dashboard itself. It previously said "2 jobs near you"
  over an empty lower half.
- The live pickup card on the customer dashboard leads with a pitched 3D map of
  the collection point.
- Claiming a job existed in three copies. One `claimJob` now.

### Verification

| Check | Result |
|---|---|
| backend | **250 tests**, 0 failures, 0 skipped |
| user app | analyze `--fatal-infos` clean, **227 tests** |
| rider app | analyze `--fatal-infos` clean, **243 tests** |
| admin | typecheck, lint, 10 tests, production build |
| Mapbox style keys | every key the app sets validated against the live style schema |
| `sync-core --check` | matches, 21 files |
| Banned characters | clean across 379 tracked files |

### Not done

The on device pass. Every fix above is verified by test, including against the
live project, but the three defects this round came from a real phone and the
screenshots are the only evidence that the fixes look right on one.

---

## Bin photos, real content copy, and the booking form

Three things in this round: the operator's bin photographs, the real text for
the About and legal pages, and the booking form those bins live on.

### Bin photos in the size picker

Four product shots were supplied. Each was trimmed to its subject, squared, and
composited onto a near white tile, then displayed in the picker on a matching
tile so three of the four blend seamlessly (the fourth was shot on grey studio
cloth, so it reads as a framed photo, which is honest). They are keyed by
catalogue `slug` in a hand authored `SpdCatalogueAssets`, not the generated
`assets.g.dart`, because they are real assets rather than Figma layers, and a
new bin size without a photo falls back to an icon rather than breaking.

The bin size field stopped being a dropdown and became a row of photo cards.
While there, the waste type dropdown became a row of colour coded cards too, and
the form's side padding, a hardcoded 38 left over from the fixed Figma canvas,
became the spacing token every other screen uses. A test loads each mapped
photo from the bundle, which passes only when the asset is both declared and
present.

### Real content for About, Learn More, Legal, Privacy and the Rider Guide

The pages shipped as one sentence placeholders. They now carry the full copy,
with the About text taken from the screenshots the operator provided and proper
Terms, Privacy and Rider Guide written to match.

The copy is one source, `supabase/content/pages.json`, and fans out two ways
through `scripts/content.mjs`: `build` regenerates migration 0025 for a fresh
database, and `publish` upserts straight to the running database over PostgREST.
The second exists because the Management API's SQL endpoint was timing out on
this project while the work was done, and publishing over the data plane the
apps already use does not depend on it. The copy was published live and read
back to confirm.

Rendering caught up with the writing: `SpdRichDocument` turns the small markup
the copy uses (## headings, - bullets, **bold**, blank line paragraphs) into
widgets, replacing the single grey `Text` wall. Seven tests pin each construct
and that unrecognised input degrades to plain text rather than vanishing.

### Decisions worth keeping

| Decision | Why |
|---|---|
| Bin photos keyed by slug, outside assets.g | They are the operator's assets, and the database stays the source of truth for which bins exist |
| Content in one JSON, built and published separately | One place to edit; a correction can land without a migration when the SQL endpoint is down |
| A tiny renderer rather than a Markdown dependency | The copy uses four constructs; a full parser, now being wound down, is far more than that |

### Verification

| Check | Result |
|---|---|
| backend | 250 tests, 0 failures, 0 skipped |
| user app | analyze clean, 237 tests |
| rider app | analyze clean, 243 tests |
| content live | all five pages published over PostgREST and read back |
| bin photos | every seeded size loads from the bundle |
| sync-core, characters | clean, 400 files |

### Still open

The subjective restyle of the screens that are theme correct but have not had a
bespoke design pass: auth, onboarding, subscription, event plan and settings.
None carry the old canvas geometry any more (the booking form was the last), so
this is polish rather than correction, and it is the one part of the request not
yet done.

---

## The bespoke pass over the remaining screens

The screens that were theme correct but had not had a design pass. Each got a
premium treatment using the primitives already in core, with no new dependency.

### Subscription

The plan cards were flat grey panels. They now have depth: the middle plan of
three is marked **Popular** with a brand glow, a gradient wash and a heavier
border, so the recommended option is obvious before a word is read. The Popular
chip sits on its own line above the name rather than inline, because inline it
fought the price for width and overran the card on a narrow screen. A short lead
in card sits above the list for anyone with no plan yet. The button keys, labels
and the unpaid/paid logic the tests pin are untouched.

### Settings, both apps

The profile row became a gradient hero card with a glowing avatar, and every
settings row got a tinted chip behind its icon, so the list reads as a set
rather than a column of bare glyphs. The rider and customer settings shared the
same two widgets verbatim, so the change was mirrored exactly.

### Event plan

A gradient banner now frames what an event plan is, in the accent colour, so the
form no longer opens cold on a bare instruction line. The side padding, a
hardcoded 39 from the Figma canvas that had slipped past the earlier sweep, is
now the spacing token.

### Left as they were

Onboarding and the auth screens were already built on the new system with
gradient art, a glow, permission priming and a photographic hero, and have their
own documented rationale. Churning them would have risked the auth layout and
validation tests for no real gain, so they were left alone.

### Verification

| Check | Result |
|---|---|
| user app | analyze clean, 237 tests |
| rider app | analyze clean, 243 tests |
| subscription flow | 7 tests, still green after the card redesign |
| sync-core, characters | clean, 400 files |

---

## No photographs, and a home screen built from one set of chrome

The operator sent a reference screenshot of a waste collection home screen and
asked for both apps to be rebuilt in that spirit, with the background images
removed.

### The photographs are gone

Three of them, and each was costing something:

| Asset | Where | Why it went |
|---|---|---|
| `authHero` | `SpdAuthScaffold`, both apps | It fought the type over it, which is why it needed a heavy three stop scrim just to make a headline readable |
| `homeHero` | customer dashboard header | Half transparent behind the greeting, and a full screen decode on every cold start |
| `logoPattern` | both splash screens | A raster tile behind the mark |

Each is now drawn: a vertical gradient that lands on the page background so
there is no edge to misalign, one or two soft radial brand glows, and a sparse
field of thin concentric arcs painted with a `CustomPainter`. The arc field is
clipped, because a stroked circle happily paints outside the box it was given.
Only the foreground marks remain: the logo, the wordmark, the Google icon and
the designer credit.

### One set of chrome, not two

The two dashboards had drifted into two different headers with two different
safe area bugs. There is now a shared `shell_chrome.dart` in core:

- `SpdHeaderBand`, the branded band. Bottom corners only, on a gradient that
  melts into the content below. The hairline bottom border is stroked by a
  painter, because a bottom-only border and a border radius cannot share one
  `BoxDecoration`. The status line is capped at 42 per cent of the row so a
  long one can never be laid out at unbounded `Row` width, and the name is the
  side that yields.
- `SpdQuickTile` and `SpdQuickTileRow`. Four across is the intent, but four
  columns of a 320dp screen at the 1.3 text scale leaves about 66dp each, which
  will not hold a two line label. So the breakpoint is **measured, not
  guessed**: it drops to two across when a column would be under 72dp.
- `SpdInfoCard`. The bullet's top offset is derived from the scaled line box, so
  it stays on the first line of its point at any text scale rather than drifting
  off it.

Both home screens are now: header band, a status card (status pill, labelled
detail rows, one wide action, a quiet reference line at the foot), quick tiles,
and an info card of rules. The customer keeps its 3D map strip on the live
pickup; the rider keeps the work map, the online card, the nearest work list and
the verification state card with its apply actions, which were a real fix and
must not regress.

### Deliberately not copied

The reference is light bodied. This app's identity is the dark palette, and
every token, screen and contrast check is built on it, so the reference's
**structure** was adopted and its colour scheme was not. The reference also has
two visible overflow errors in it; "must not overflow at 320dp at the 1.3 text
scale" was made a hard requirement with tests instead.

### Verification

Run independently afterwards, not taken from the agents' own reports:

| Check | Result |
|---|---|
| user app | format and analyze clean, **256 tests** |
| rider app | format and analyze clean, **269 tests** |
| `sync-core --check` | matches, 24 files |
| banned characters | clean, 408 files |
| photo backgrounds | no reference to `authHero`, `homeHero` or `logoPattern` remains in either app |

One wrinkle worth recording: the first full run showed two failures in
`dashboard_live_pickup_test.dart`. They were contention, not regressions. That
run took 6m53s because other agents were running `flutter test` at the same
time; the same suite passed in 30s once it had the machine to itself, and the
file passes in isolation.

Two pre-existing tests in `auth_layout_test.dart` measured the hero through
`find.byType(Image).first`, which no longer exists. They were repointed at a new
`SpdAuthScaffold.heroKey`, and the "survives a missing hero image" case became
"needs no bundled artwork to draw its hero", which is the thing now worth
asserting.

---

## Sign in and sign up, rebuilt from a judge panel

Three independent design directions were proposed for the four auth screens,
scored on visual impact, on usability for someone on a mid range Android over a
slow connection, and on risk of regressing behaviour. The winner became the
spine and the best ideas from the runners up were grafted onto it.

| Direction | Impact | Usability | Low risk | Total |
|---|---|---|---|---|
| **Front Desk** one brand axis, one recessed form card, honest fine print | 7 | 8 | 9 | **24** |
| Doorstep: short steps, progress rail, drawn +233 prefix | 7 | 9 | 6 | 22 |
| First Light: parallax hero, glass card, pressable sink | 9 | 5 | 4 | 18 |

First Light looked the best and lost on the audience the brief names. Its glass
card wraps a `BackdropFilter`, which rasterises the whole drawn hero every frame
while the form scrolls, and its parallax rebuilt a subtree per scroll frame, on
exactly the hardware this service runs on. It also reached up into
`SpdAuthScaffold`, a file that task was told not to touch. Doorstep had the
sharpest reading of the real problem but rewrote the back gesture and
duplicated validation ordering inside the page, which is a large behavioural
change against a hard preserve-everything constraint.

### What the panel found that a single pass would have missed

Three of these are content and measurement bugs, not styling:

- **The heading provably wrapped.** `SpdText.display` is 40/w800 with -1.2
  tracking, so at the 1.3 text scale "Welcome back" needs about 310dp against
  the 272dp usable inside a 320dp screen. It is now `headlineLarge`, which
  lands near 236dp and holds one line.
- **The password hint was a lie.** It said "At least 8 characters" while
  `AuthValidators.password` also demands a lower case letter, an upper case
  letter and a digit. On a slow connection that costs a failed round trip to
  discover. There is now a live requirement strip mirroring all four rules with
  the same regexes the validator uses.
- **The Google button explained itself only in a tooltip**, which no touch user
  will ever see. It now carries a visible caption.

### A bug the build caught in its own work

A flat `LengthLimitingTextInputFormatter(10)` after `digitsOnly` turned a pasted
or autofilled `+233 54 749 9601` into `2335474996`: the plus is dropped, the
country code survives, and the result is a plausible wrong number. The formatter
now checks length before the prefix, because `0233XXXXXX` is a real local number
that begins with 233.

### Parity

The two apps' auth files were identical apart from one line of copy each, and
still are. Verified by diffing both pairs: exactly one changed line in each.

### Verification

Run independently, not taken from the agents' reports:

| Check | Result |
|---|---|
| user app | format and analyze clean, **287 tests** |
| rider app | format and analyze clean, **301 tests** |
| `sync-core --check` | matches, 24 files |
| banned characters | clean, 408 files |
| parity | one copy line differs in each of the two file pairs |

## Light and dark across all three systems, and a rebuilt walkthrough

Two pieces of work: the apps now follow the phone's theme with a toggle, and the
first run walkthrough is drawn, animated and present in the rider app for the
first time.

### Theme awareness

The light palette had existed and been contrast checked for a long time behind
`ThemeMode.dark`. The condition for turning it on was written in `theme.dart`:
no screen may read the static `SpdColors`, because that is permanently the dark
roles. That condition had quietly been met, so the switch was mostly wiring plus
the places that could not follow a rebuild.

- `SpdThemeStore` and `SpdThemeController` hold the choice, defaulting to
  system. Stored outside `LocalCache`, which sign out wipes, for the same reason
  the onboarding flag is: appearance is a fact about the handset, not about
  whoever is signed in. Seeded synchronously so the first frame is already right
  rather than flipping after one frame of the default.
- `SpdThemeToggle` offers three segments, not a switch. Following the system is
  not a midpoint between light and dark, and the usual workaround of a switch
  plus a separate automatic row makes somebody operate two controls to express
  one preference. It drops to glyphs alone below 272dp, which is where "System"
  starts to clip at the 1.3 text scale ceiling.
- The console follows `prefers-color-scheme` through the stylesheet, so it
  matches the desktop before any script runs and with scripting off. An inline
  head script stamps `data-theme` only for an explicit choice, and that choice
  is excluded from the media query rather than relying on source order.

### Three real defects, not just wiring

- **The status bar.** The overlay style was set once at startup from the dark
  palette, so under the light theme the clock and the battery disappeared into a
  near white bar. It is now derived from the active brightness in one place that
  the app bar theme and `SpdSystemBars` both read.
- **The map ignored the setting entirely.** It is the one surface that cannot
  follow a theme by rebuilding: its colours live in the native renderer, set
  once over a platform channel, and its markers are rasterised to PNG bytes
  before being handed over. A switch to light left a dark basemap with
  dark drawn pins on a light scaffold.
- **The basemap's lighting fought its own colours.** `lightPreset` was chosen
  purely by the clock, so a light themed app at nine in the evening sent the
  light map colours and the `night` preset together, and the preset won: a near
  black basemap under a white interface. The preset is now bounded by the theme,
  with the clock still choosing within it. The allowed values are checked
  against the live Mapbox style schema.

The console's map was pinned to `dark-v11` and its popup text forced to black.
Both now follow the resolved theme, watched through `matchMedia` and a
`MutationObserver` so a toggle click moves the map rather than needing a reload.

### A vacuous test, caught by mutation

The first version of the system bars test asserted on `statusBarIconBrightness`.
It passed with the bug deliberately reintroduced, because the framework emits its
own `SystemUiOverlayStyle.dark` during the same sequence and that style carries
the same icon brightness as ours. The assertion now uses the navigation bar
colour, which is the palette background for ours and pure black for the
framework's, and it fails when the bug is put back.

### The walkthrough

Drawn artwork rather than bundled GIFs, and the reason is not purity. A frame
here has to follow the theme, and an animated GIF carries its own baked
background, so on a light phone it is a dark rectangle in the middle of a light
screen. It also has to weigh nothing: this is the first thing a new customer
waits for on a patchy connection, and seven animated frames as GIFs is several
megabytes of APK. Seven scenes are a few kilobytes of code, stay sharp at any
size, and cost nothing to download. The one real photograph is the operator's own
bin photography, where a product shot genuinely beats a drawing and the licence
is not in question.

The rider app had no walkthrough at all. It went from the splash straight to a
sign in form, which is worse here than in the customer app: a rider is being
asked to sign up to work, and nothing had said what the work pays, how jobs
reach them, or what the app needs from their phone. It now has five steps and a
tested route gate, extracted from the router the way the customer app's already
was.

### Three bugs the walkthrough work surfaced

- **A dropped tap.** The action area was wrapped in an `AnimatedSize`, which
  clips to its animating height. For a quarter of a second after the last step
  arrives, the decline is laid out, painted and visible but outside the clip and
  therefore not hittable, so anyone who reaches the step and goes straight for it
  loses that press.
- **A strand with no exit.** `Geolocator.isLocationServiceEnabled` and
  `checkPermission` had no timeout, and the decline was disabled while a request
  was in flight. A wedged location service, which happens on these handsets, left
  a spinning button and nothing else to press. The two instant checks are now
  bounded and the decline stays live. `requestPermission` is deliberately not
  bounded: it is waiting for a person to answer a dialog.
- **A dead button on the next step.** A permission request outlives the step that
  started it, and a pending request made the following step's primary control
  show a spinner instead of its label and refuse presses. Requests are now
  scoped to the step that began them, so a late answer is dropped.

### Verification

Run independently, and the important assertions mutation tested: each was
re-run with its bug deliberately reintroduced and confirmed to fail.

| Check | Result |
|---|---|
| user app | format and analyze clean, **337 tests** |
| rider app | format and analyze clean, **367 tests** |
| admin console | lint, typecheck and build clean, **24 tests** |
| backend geo suite | **12 tests**, including live Mapbox schema checks |
| `sync-core --check` | matches, 26 files |
| banned characters | clean, 427 files |

The artwork's central claim is checked against pixels rather than against the
code: the same scene is rendered in both themes and the frames compared, with
more than half the bytes required to differ. Pinning the painter to the dark
palette fails it.

### Still outstanding

Nothing here has been seen on a device. Every change is verified by tests,
including at 320dp and the 1.3 text scale ceiling, but the walkthrough and the
theme are both visual and screenshots are how they should finally be judged.

## Two field reports: late sign up codes, and a control nobody could find

### 1. Sign up codes arriving late or not at all

The project was relaying auth mail through Gmail, from a personal gmail.com
account, with an app password:

    smtp_host = smtp.gmail.com
    smtp_user = <a personal gmail account>

That is not a transactional mail path, and it fails in exactly the way that was
reported rather than in an obvious one.

- It is a **first contact message from an unknown personal address** carrying a
  six digit code and a link. For a recipient who has never corresponded with
  that account, that is close to what a spam filter is built to catch. The usual
  outcome is the spam folder or a delayed delivery, not a rejection.
- **Google throttles app password SMTP from datacentre addresses.** Supabase
  sends from its own hosts, so Google sees a personal account relaying from
  somewhere it does not associate with that person, and defers with a 4xx. A
  deferral is a later delivery, not an error.
- **Gmail's send limit is daily and shared with the account owner's own mail.**
  Once hit, every code stops going out.
- **There is no delivery record at all.** No bounce handling, no log of whether
  a given code was accepted. When somebody says they did not get it, there is
  nothing to check.

The reason this looked intermittent rather than broken: when Gmail accepts and
then queues, Supabase's send call **succeeds**. The app is told the code was
sent, the person is told to check their email, and the message is in a queue.
No error appears anywhere.

The fix is a transactional provider sending from the service's own domain, which
needs a provider choice and DNS records that cannot be done from here. What is
done is `scripts/smtp.mjs`, so the switch is one reviewable command rather than
a dashboard visit nobody can diff:

    npm run smtp:show            what the project is sending through, and why it is wrong
    npm run smtp:apply           write SMTP_* from .env to the project
    npm run smtp:probe -- <email>  send a real code and time the call

`apply` refuses an `SMTP_FROM` on a consumer mail domain, because sending
service mail from one is the problem being fixed, and it says plainly that the
switch is not finished until SPF and DKIM are published. `probe` is explicit
about what it cannot prove: an accepted message is also a queued one, which is
how this hid in the first place.

### The half of it that was ours

A late code is a mail problem, but the screen somebody waits on made it worse
than it had to be. It showed the address they had typed in 12px grey inside a
longer sentence, said nothing about a spam folder, and offered a resend as the
only thing to do, which pushes another message into the same queue.

Of the three reasons a code does not arrive, this screen can answer two:

- The address is now on its own line in the primary text colour. A typo in it is
  a perfectly good reason for a code never to arrive, and the only cause the
  person can fix themselves, so there is a way back to change it.
- The spam folder is named, first, because it is the likeliest answer and the one
  nobody thinks of.
- It says that resending more often makes the wait longer rather than shorter.

The side padding here was a hardcoded 38 traced off the fixed Figma canvas, the
third screen in the apps to carry one.

**A mistake caught by its own test.** The help block went in above the Continue
button, which pushed the primary action off the bottom of a 320 by 640 screen.
Most people arrive with the code in front of them and need nothing but that
button. Help is now below it, and a test measures that Continue is in view.

### 2. "Use my location" could not be found

It was a grey `TextButton.icon` in `textSecondary`, wedged between the search
field and the suggestions list: the least prominent thing on the screen, while
being, by the widget's own doc comment, "how most people answer this question".
Styled in the colour this design system uses for supporting copy, it read as a
footnote. People typed instead, which in Ghana means typing a street name that
is often not how the place is known.

It is now a control: full width, its own surface, a brand coloured glyph in a
chip, the label in the primary text colour and a line saying what it saves you.
Deliberately not the primary fill, because the primary action on these screens
is confirming the address, and two filled buttons competing is how neither gets
read.

### Verification

| Check | Result |
|---|---|
| user app | analyze and format clean, **356 tests** |
| rider app | analyze and format clean, **386 tests** |
| backend geo suite | **12 tests** |
| `sync-core --check` | matches, 26 files |
| banned characters | clean, 430 files |

Mutation tested: putting the label back to `textSecondary` fails the visibility
test, and moving the help block back above Continue fails the reachability test.

### Still outstanding

The mail provider switch needs a decision and DNS. Until it is made, codes will
keep arriving late for some people, and no change in the app alters that.

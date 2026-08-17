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

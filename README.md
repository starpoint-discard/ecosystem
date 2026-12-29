# Starpoint Discard

"Your Smart Waste Disposal" - an on-demand waste collection service in Ghana.
Customers book a pickup, riders collect it, and operations runs the whole thing
from a console.

## Building the apps

```
flutter build apk --release --dart-define-from-file=env.json
```

## Demo accounts

Three demo accounts live on the Supabase project: a customer, a rider and an
administrator. The backend tooling creates them, generates a password that
satisfies the project policy, and prints it once:

```
cd starpoint_backend && npm run demo:create
```

| Role | Email | Name |
|---|---|---|
| user | demo.customer@example.com | Akosua Darko |
| rider | demo.rider@example.com | Kwame Asante |
| admin | demo.admin@example.com | Starpoint Operations |

`npm run demo:list` reports their current state, and running `demo:create` again
resets all three to a fresh password. These are real accounts on the live
project, so no password for them is recorded in this repository. Read it from
the command output, and keep it out of files that git tracks.

The admin role is granted only by `starpoint_backend/scripts/admin.mjs`, which
needs the service role key. The sign up trigger writes `role='user'`
unconditionally, so no account can promote itself through the console.

## The four systems

| Folder | What it is | Stack |
|---|---|---|
| `starpoint_backend/` | Schema, row level security, business functions | Postgres 17, PostGIS, Supabase |
| `starpoint_discard_userapp/` | Customer app | Flutter |
| `starpoint_discard_riderapp/` | Rider app | Flutter |
| `starpoint_discard_admin/` | Operations console | Next.js 16, React 19 |
| `tools/figma-sync/` | Turns the Figma file into design tokens and assets | Node, no dependencies |
| `design/` | Extracted tokens, 152 screen specs, artwork | generated |

**Each app folder is self contained.** No shared package, no sibling checkout
needed. Copy any one of them out and it still builds, tests and releases. The
design layer is generated into all of them by `tools/figma-sync`, so it cannot
drift.

## Getting started

Every system needs its own config file, and all of them are gitignored:

```
cp .env.example .env                                  # backend and tooling
cp env.example.json starpoint_discard_userapp/env.json
cp env.example.json starpoint_discard_riderapp/env.json
cp starpoint_discard_admin/.env.example starpoint_discard_admin/.env.local
```

Nothing in the client configs is secret. The publishable key grants nothing on
its own, because every table is protected by row level security.

```
cd starpoint_backend      && npm run migrate && npm run seed && npm test
cd starpoint_discard_userapp  && flutter pub get && flutter run --dart-define-from-file=env.json
cd starpoint_discard_riderapp && flutter pub get && flutter run --dart-define-from-file=env.json
cd starpoint_discard_admin    && npm install && npm run dev
```

## How it is put together

**The database is the security boundary.** Clients talk to PostgREST directly,
and row level security decides what each one sees. There is no API tier to keep
in sync, and the admin console runs its queries as the signed in operator rather
than as the service role, so its permissions are tested rather than assumed.

**Money is computed in the database, never on a client.** `quote_pickup` prices
a job and `create_pickup` prices it again on submit; a test asserts the two
agree. Settling a payment is closed to clients entirely.

**Status moves only along legal edges.** A trigger enforces the pickup state
machine and writes an immutable audit row on every transition, so a client
cannot skip a step and no code path can forget to record one.

**Everything is open source with no vendor keys**: flutter_map over CARTO's dark
basemap, Nominatim geocoding, OSRM routing, geolocator, Material Symbols, and
Inter and Poppins bundled rather than fetched at runtime.

### Map tiles

All three services render OpenStreetMap data and need no key. Each is
overridable at build time so any of them can be self hosted without touching
app code:

| Setting | Default | Purpose |
| --- | --- | --- |
| `SPD_TILE_URL` | CARTO `dark_all` | Raster basemap |
| `SPD_NOMINATIM_URL` | `nominatim.openstreetmap.org` | Address search |
| `SPD_OSRM_URL` | `routing.openstreetmap.de/routed-car` | Rider routing |

Two things to know before this carries real traffic.

**`SPD_TILE_URL` must be a raster endpoint.** flutter_map decodes tile bytes as
an image. The original default pointed at OpenFreeMap, which serves vector
tiles only and answered every raster request with HTTP 200 and an empty body:
every map in the product rendered blank while the status code said success.
`starpoint_backend/tests/geo_services.test.mjs` now fetches a real tile over
Accra and asserts the bytes decode, which is the only kind of check that catches
this.

**The public endpoints are free but not unmetered.** CARTO's basemaps and the
public Nominatim and OSRM instances all carry fair use limits that a busy
ride hailing style service will eventually exceed. None of them will invoice
you; they will rate limit or block, which looks like the map breaking. Before
volume grows, self host or move to a paid provider and set the three variables
above. Nothing else has to change.

## Administrators

There is no way to make an admin from any of the three apps, by design. The sign
up trigger writes `role = 'user'` unconditionally and ignores client supplied
metadata, because anything else would let a stranger grant themselves the
operations console during sign up. Elevating a role needs the service role key,
so it happens here:

```
cd starpoint_backend
node scripts/admin.mjs list
node scripts/admin.mjs promote <email>   # they signed up already: usual case
node scripts/admin.mjs create <email>    # no account yet: the first admin
node scripts/admin.mjs invite <email>    # create, then email a set-password link
node scripts/admin.mjs revoke <email>
```

`revoke` refuses to remove the last administrator, since that locks everyone out
of the console and the only way back is this script.

`node scripts/admin.mjs prune` deletes the accounts the test suite leaves behind.
`cleanup()` runs in an `after` hook, so a suite that fails, times out or is
interrupted never reaches it, and those users stay on the project. Some of them
hold the admin or rider role, because the policy tests need something to test
against. Run `prune:dry` first to see what would go; only the generated
`spdtest_<uuid>@example.com` pattern is ever matched.

## Verification

`.github/workflows/ci.yml` runs all of it. Locally:

```
node tools/check-characters.mjs                    # banned characters
cd starpoint_backend      && npm test              # 178 database, RLS, realtime and geo tests
cd starpoint_discard_userapp  && flutter test      # 163 tests
cd starpoint_discard_riderapp && flutter test      # 156 tests
cd starpoint_discard_admin    && npm run typecheck && npm run lint && npm test
```

The row level security suite runs as real signed in users over HTTP rather than
through the service role, because testing policies with a key that bypasses them
proves nothing. Every policy is asserted on both sides: what a user may do, and
what they must not.

The Realtime suite opens real websockets with real user JWTs and asserts the
same thing on the streaming path: subscribing with no client side filter must
not deliver another customer's notifications, pickups, live trip position,
payment settlements or private job messages.

## Before launch

See `PROGRESS.md` for the full record, including every deviation from the Figma
design.

**Custom SMTP is configured** (Gmail), so sign up works and the test suite runs
with nothing skipped. Gmail allows roughly 500 messages a day and is not a
transactional sender, so move `smtp_*` to a real provider before volume grows.

Still needs you: **rotate the credentials** that were shared in plaintext, which
now includes the Gmail app password alongside the Supabase `service_role` key,
database password, S3 secret, Management PAT and Figma PAT. An app password is
revocable from the Google account security page.

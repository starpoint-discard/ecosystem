# Starpoint Discard

"Your Smart Waste Disposal" - an on-demand waste collection service in Ghana.
Customers book a pickup, riders collect it, and operations runs the whole thing
from a console.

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

**Everything is open source with no vendor keys**: flutter_map over OpenFreeMap
tiles, Nominatim geocoding, OSRM routing, geolocator, Material Symbols, and
Inter and Poppins bundled rather than fetched at runtime.

## Verification

`.github/workflows/ci.yml` runs all of it. Locally:

```
node tools/check-characters.mjs                    # banned characters
cd starpoint_backend      && npm test              # 169 database, RLS and realtime tests
cd starpoint_discard_userapp  && flutter test      # 77 tests
cd starpoint_discard_riderapp && flutter test      # 77 tests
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

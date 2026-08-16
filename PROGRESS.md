# Starpoint Discard: build progress

"Your Smart Waste Disposal" - an on-demand paid waste collection service in Ghana.
Four systems: user app (Flutter), rider app (Flutter), admin (Next.js), backend (Supabase).

Plan of record: `.claude/plans/meticulously-go-through-it-binary-hummingbird.md`.

## Status

| Slice | Scope | State |
|-------|-------|-------|
| 0 | Figma pull, design tokens, scaffolding | **done and verified** |
| 1 | Schema, RLS, storage | not started |
| 2 | Auth end to end | not started |
| 3 | Request pickup + rider claim | not started |
| 4 | Fulfilment, tracking, completion | not started |
| 5 | Payments, subscriptions, event plans | not started |
| 6 | Support and content | not started |
| 7 | Admin operations | not started |
| 8 | Hardening and release | not started |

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

**`packages/spd_core`.** Design system (`SpdTheme`, `SpdMotion`, `SpdFadeIn`), the
generated tokens, `Result` and `Failure`, Supabase bootstrap with full Postgres and
auth error mapping, and the geo stack (`GeoService`, distance, bearing, Ghana Post
digital address validation, polyline decoding). 27 unit tests, all passing.

**Both Flutter apps.** Feature-based clean architecture skeleton, Riverpod, go_router,
and a design system page that doubles as a living style guide and as the Slice 0
proof that tokens, bundled fonts, Material Symbols and motion all resolve on device.

| Check | Result |
|-------|--------|
| `flutter analyze` on all three packages | no issues |
| `spd_core` unit tests | 27 passed |
| user app widget tests | 8 passed |
| rider app widget tests | 8 passed |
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

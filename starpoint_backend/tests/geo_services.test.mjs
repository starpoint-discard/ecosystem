/**
 * The third party map services the apps depend on, checked against reality.
 *
 * This suite exists because of a failure that no amount of unit testing would
 * have caught. Both apps were configured to fetch raster map tiles from
 * OpenFreeMap, which serves *vector* tiles only. Every request returned
 * HTTP 200 with an empty body, so the image decoder was handed zero bytes and
 * every map in the product rendered blank, forever, on every screen. The only
 * symptom was decoder noise in the Android log, and an empty `errorTileCallback`
 * meant the app itself never noticed.
 *
 * A status code check would not have caught it: the server said 200. Mocking
 * would not have caught it: a mock returns whatever we tell it to. The only
 * thing that catches this class of bug is asking the real endpoint for real
 * bytes and checking that what comes back is what we think it is.
 *
 * The configured values are read out of the app source rather than restated
 * here. A test that hardcodes its own copy of the URL proves only that the copy
 * works, and would have passed happily while the apps stayed blank.
 */
import { test, describe } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const ENV_DART = resolve(
  REPO,
  'starpoint_discard_userapp/lib/core/core/env.dart',
);

/** Reads a `String.fromEnvironment` default out of the Dart config. */
function dartDefault(name) {
  const source = readFileSync(ENV_DART, 'utf8');
  const pattern = new RegExp(
    `fromEnvironment\\(\\s*'${name}',\\s*defaultValue:\\s*\\n?\\s*'([^']+)'`,
  );
  const match = source.match(pattern);
  assert.ok(match, `Could not find a default for ${name} in env.dart`);
  return match[1];
}

/**
 * A tile covering Accra, where the service operates.
 *
 * Deliberately not 0/0/0 or an ocean tile: those are blank almost everywhere
 * and can be a valid image of nothing, which would let a broken source pass.
 */
const ACCRA_TILE = { z: 12, x: 2045, y: 1984 };

const USER_AGENT = 'StarpointDiscard/1.0 (support@starpointdiscard.com)';

const fetchWithTimeout = (url, options = {}) =>
  fetch(url, {
    ...options,
    headers: { 'User-Agent': USER_AGENT, ...(options.headers ?? {}) },
    signal: AbortSignal.timeout(20_000),
  });

describe('map tiles', () => {
  const template = dartDefault('SPD_TILE_URL');

  const tileUrl = ({ z, x, y }, { retina = false } = {}) =>
    template
      .replace('{s}', 'a')
      .replace('{z}', z)
      .replace('{x}', x)
      .replace('{y}', y)
      .replace('{r}', retina ? '@2x' : '');

  test('the configured template is a raster endpoint', () => {
    // flutter_map's TileLayer decodes bytes as an image. Pointing it at a
    // vector tile service is the exact mistake this suite was written for, and
    // it is visible in the URL before a single request is made.
    assert.match(
      template,
      /\.(png|jpe?g|webp)(\?|$)/,
      `Tile template "${template}" does not end in a raster extension. ` +
        'flutter_map cannot decode vector tiles.',
    );
    assert.ok(
      !/openfreemap\.org/.test(template),
      'OpenFreeMap serves vector tiles only and returns empty bodies for ' +
        'raster requests.',
    );
  });

  test('a real tile over Accra comes back as a decodable image', async () => {
    const response = await fetchWithTimeout(tileUrl(ACCRA_TILE));
    assert.equal(response.status, 200);

    const type = response.headers.get('content-type') ?? '';
    assert.match(
      type,
      /^image\//,
      `Expected an image, got "${type}". This is how the blank map bug looked: ` +
        'a 200 response carrying something that is not an image.',
    );

    const bytes = Buffer.from(await response.arrayBuffer());

    // The heart of the regression. The broken source answered 200 with zero
    // bytes, which every status check in the stack treated as success.
    assert.ok(
      bytes.length > 1000,
      `Tile body was ${bytes.length} bytes. An empty or near empty body is ` +
        'what left every map blank.',
    );

    // Magic numbers, so a JSON error page or an HTML 404 body cannot pass by
    // being large enough.
    const isPng = bytes.subarray(0, 8).equals(
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    );
    const isJpeg = bytes[0] === 0xff && bytes[1] === 0xd8;
    const isWebp =
      bytes.subarray(0, 4).toString('ascii') === 'RIFF' &&
      bytes.subarray(8, 12).toString('ascii') === 'WEBP';
    assert.ok(
      isPng || isJpeg || isWebp,
      'Tile bytes do not begin with a PNG, JPEG or WebP signature.',
    );
  });

  test('every subdomain serves tiles', async () => {
    // A sharded template that names a host which does not resolve fails for a
    // quarter of tiles, which looks like a flaky connection rather than a bug.
    if (!template.includes('{s}')) return;

    const subdomains = readFileSync(ENV_DART, 'utf8')
      .match(/tileSubdomains = <String>\[([^\]]+)\]/)?.[1]
      ?.match(/'([^']+)'/g)
      ?.map((s) => s.replaceAll("'", ''));
    assert.ok(subdomains?.length, 'Template uses {s} but no subdomains exist.');

    for (const subdomain of subdomains) {
      const url = tileUrl(ACCRA_TILE).replace('//a.', `//${subdomain}.`);
      const response = await fetchWithTimeout(url, { method: 'GET' });
      assert.equal(response.status, 200, `Subdomain ${subdomain} failed.`);
      const bytes = Buffer.from(await response.arrayBuffer());
      assert.ok(bytes.length > 1000, `Subdomain ${subdomain} served nothing.`);
    }
  });

  test('the retina variant exists, since {r} asks for it', async () => {
    if (!template.includes('{r}')) return;

    const response = await fetchWithTimeout(tileUrl(ACCRA_TILE, { retina: true }));
    assert.equal(
      response.status,
      200,
      'The template contains {r}, so flutter_map requests @2x tiles on dense ' +
        'screens. If those 404 the map is blank on most modern phones.',
    );
    const bytes = Buffer.from(await response.arrayBuffer());
    assert.ok(bytes.length > 1000, 'Retina tile body was empty.');
  });

  test('tiles are served at the zoom the app allows', async () => {
    // SpdMap sets maxNativeZoom to 20. Requesting past a source's real maximum
    // returns an error tile, so the map goes blank exactly when a rider zooms
    // in to find a gate.
    const deepZoom = { z: 20, x: 523743, y: 507939 };
    const response = await fetchWithTimeout(tileUrl(deepZoom));
    assert.equal(response.status, 200, 'Zoom 20 is not served by this source.');

    // Checking only the status here would let the original bug through, since
    // the broken source answered 200 for every zoom it did not serve.
    const bytes = Buffer.from(await response.arrayBuffer());
    assert.ok(bytes.length > 100, 'Zoom 20 returned an empty tile.');
  });
});

describe('geocoding and routing', () => {
  const nominatim = dartDefault('SPD_NOMINATIM_URL');
  const osrm = dartDefault('SPD_OSRM_URL');

  test('address search returns places with coordinates', async () => {
    // The autocomplete is only useful because each suggestion carries a
    // position: a rider has to arrive at the place, not at a string.
    const url =
      `${nominatim}/search?q=Osu&format=jsonv2&addressdetails=1` +
      '&limit=5&countrycodes=gh';
    const response = await fetchWithTimeout(url, {
      headers: { Accept: 'application/json' },
    });
    assert.equal(response.status, 200);

    const places = await response.json();
    assert.ok(Array.isArray(places) && places.length > 0, 'No results for Osu.');

    for (const place of places) {
      assert.ok(place.display_name, 'A result had no display name to show.');
      assert.ok(
        Number.isFinite(Number(place.lat)) && Number.isFinite(Number(place.lon)),
        'A result had no usable coordinates.',
      );
    }
  });

  test('search is biased to Ghana', async () => {
    // Without the country filter, "Accra" style queries return matches from
    // everywhere and the top suggestion can be on another continent.
    const url =
      `${nominatim}/search?q=Ring+Road&format=jsonv2&addressdetails=1` +
      '&limit=5&countrycodes=gh';
    const response = await fetchWithTimeout(url, {
      headers: { Accept: 'application/json' },
    });
    const places = await response.json();

    for (const place of places) {
      assert.match(
        place.display_name,
        /Ghana$/,
        `"${place.display_name}" is outside Ghana despite the country filter.`,
      );
    }
  });

  test('reverse geocoding names a point', async () => {
    const url =
      `${nominatim}/reverse?lat=5.6037&lon=-0.187&format=jsonv2` +
      '&addressdetails=1';
    const response = await fetchWithTimeout(url, {
      headers: { Accept: 'application/json' },
    });
    assert.equal(response.status, 200);

    const place = await response.json();
    assert.ok(place.display_name, 'Reverse geocoding returned no address.');
  });

  test('routing returns a drivable line with turn by turn steps', async () => {
    const url =
      `${osrm}/route/v1/driving/-0.187,5.6037;-0.1969,5.556` +
      '?overview=full&geometries=polyline6&steps=true';
    const response = await fetchWithTimeout(url);
    assert.equal(response.status, 200);

    const body = await response.json();
    assert.equal(body.code, 'Ok');
    assert.ok(body.routes?.length > 0, 'No route between two Accra points.');

    const [route] = body.routes;
    assert.ok(route.distance > 0, 'Route had no distance.');
    assert.ok(route.duration > 0, 'Route had no duration, so ETA would be zero.');
    assert.ok(
      typeof route.geometry === 'string' && route.geometry.length > 0,
      'Route had no geometry, so nothing would draw on the map.',
    );
    assert.ok(
      route.legs?.[0]?.steps?.length > 0,
      'Route had no steps, so the rider gets no turn by turn guidance.',
    );
  });
});

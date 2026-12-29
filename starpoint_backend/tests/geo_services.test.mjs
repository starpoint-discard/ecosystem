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

/** A vector tile covering Accra, for the Mapbox basemap. */
const ACCRA_VECTOR_TILE = { z: 15, x: 16365, y: 15875 };

const ENV_JSON = resolve(REPO, 'env.json');
const MAP_DART = resolve(
  REPO,
  'starpoint_discard_userapp/lib/core/design/map.dart',
);

/** Reads a build value out of env.json. */
function envValue(name) {
  const config = JSON.parse(readFileSync(ENV_JSON, 'utf8'));
  const value = config[name];
  assert.ok(value, `${name} is not set in env.json`);
  return value;
}

/**
 * The Standard style configuration keys the app actually sets, read out of
 * map.dart rather than restated here.
 *
 * Mapbox ignores a configuration key it does not recognise, so a renamed key
 * does not throw: it leaves the basemap untinted and stock looking, while every
 * test that only checks the style loads keeps passing. Reading the real list and
 * checking it against the style's own schema is what catches that.
 */
function styleConfigKeys() {
  const source = readFileSync(MAP_DART, 'utf8');

  // The app sends its configuration in two batches, because one unknown key
  // makes the SDK reject the whole map it is given and the colours must not
  // be lost along with an unsupported extra. Both batches are read.
  const marker = '_configure({';
  const keys = [];
  let from = source.indexOf(marker);
  assert.ok(from >= 0, 'Could not find a style configuration block in map.dart');

  while (from >= 0) {
    const body = source.slice(from + marker.length);
    const close = body.indexOf('});');
    assert.ok(close > 0, 'Style configuration block is not closed');
    for (const line of body.slice(0, close).split('\n')) {
      const quoted = line.indexOf("'");
      if (quoted < 0) continue;
      const shut = line.indexOf("'", quoted + 1);
      if (shut < 0) continue;
      if (line.slice(shut + 1).trimStart().startsWith(':')) {
        keys.push(line.slice(quoted + 1, shut));
      }
    }
    from = source.indexOf(marker, from + marker.length);
  }

  assert.ok(keys.length > 5, `Expected several config keys, found ${keys.length}`);
  return keys;
}


const USER_AGENT = 'StarpointDiscard/1.0 (support@starpointdiscard.com)';

const fetchWithTimeout = (url, options = {}) =>
  fetch(url, {
    ...options,
    headers: { 'User-Agent': USER_AGENT, ...(options.headers ?? {}) },
    signal: AbortSignal.timeout(20_000),
  });

describe('mapbox basemap', () => {
  const styleUri = dartDefault('SPD_MAPBOX_STYLE');
  const token = envValue('MAPBOX_PUBLIC_TOKEN');

  // mapbox://styles/<owner>/<id> is what the SDK takes; the HTTP form is what
  // the Styles API takes. Converting here keeps one source for the style.
  const styleApiUrl = () => {
    const prefix = 'mapbox://styles/';
    assert.ok(styleUri.startsWith(prefix), `${styleUri} is not a mapbox:// style URI`);
    const path = styleUri.slice(prefix.length);
    return `https://api.mapbox.com/styles/v1/${path}?access_token=${token}`;
  };

  test('the configured style is a mapbox style uri', () => {
    assert.ok(styleUri.startsWith('mapbox://styles/'), styleUri);
  });

  test('the token is a public token, not a secret one', () => {
    // A secret sk token in a shipped app is a credential leak, and it is also
    // the wrong kind: the SDK wants the public one.
    assert.ok(token.startsWith('pk.'), 'MAPBOX_PUBLIC_TOKEN must be a pk token');
    assert.ok(!token.startsWith('sk.'), 'a secret token must never be shipped');
  });

  test('the token is accepted by mapbox', async () => {
    const response = await fetchWithTimeout(
      `https://api.mapbox.com/tokens/v2?access_token=${token}`,
    );
    assert.equal(response.status, 200, 'token rejected by Mapbox');
    const body = await response.json();
    assert.equal(body.code, 'TokenValid');
  });

  test('the style resolves and carries real layers', async () => {
    const response = await fetchWithTimeout(styleApiUrl());
    assert.equal(response.status, 200, `style ${styleUri} did not resolve`);
    const style = await response.json();
    assert.ok(style.name, 'style has no name');
    assert.ok(Array.isArray(style.layers) && style.layers.length > 0);
    assert.ok(style.sources && Object.keys(style.sources).length > 0);
  });

  test('every configuration key the app sets exists in the style schema', async () => {
    const response = await fetchWithTimeout(styleApiUrl());
    assert.equal(response.status, 200);
    const style = await response.json();
    assert.ok(style.schema, 'the style exposes no configuration schema');

    const valid = new Set(Object.keys(style.schema));
    const unknown = styleConfigKeys().filter((key) => !valid.has(key));
    assert.deepEqual(
      unknown,
      [],
      `map.dart sets configuration keys the style does not define: ${unknown.join(', ')}. ` +
        'Mapbox ignores these silently, so the basemap would render untinted.',
    );
  });

  test('a real vector tile over Accra comes back with substance', async () => {
    const { z, x, y } = ACCRA_VECTOR_TILE;
    const response = await fetchWithTimeout(
      `https://api.mapbox.com/v4/mapbox.mapbox-streets-v8/${z}/${x}/${y}.mvt` +
        `?access_token=${token}`,
    );
    assert.equal(response.status, 200);
    const bytes = new Uint8Array(await response.arrayBuffer());
    // The lesson from the blank map: a 200 proves nothing. Accra at z15 is a
    // dense city tile, so a few hundred bytes would mean an empty tile.
    assert.ok(
      bytes.length > 10_000,
      `expected a dense vector tile, got ${bytes.length} bytes`,
    );
  });
});

describe('the basemap follows the app theme', () => {
  const styleUri = dartDefault('SPD_MAPBOX_STYLE');
  const token = envValue('MAPBOX_PUBLIC_TOKEN');
  const source = () => readFileSync(MAP_DART, 'utf8');

  /**
   * Every lightPreset the app can send.
   *
   * The preset is not a colour, it is a light source: it sets the sky, the
   * shadows and how far the ground is lifted or sunk, so it has to agree with
   * the palette sent beside it. Chosen purely by the clock, as it was, a
   * light-themed app at nine in the evening sent the light map colours and the
   * `night` preset together and the preset won, giving a near black basemap
   * under a white interface.
   */
  function presets() {
    const text = source();
    const marker = 'String spdMapLightPreset(';
    const from = text.indexOf(marker);
    assert.ok(from >= 0, 'map.dart no longer chooses a lightPreset');
    const body = text.slice(from, text.indexOf('\n  }', from));
    return [...body.matchAll(/'([a-z]+)'/g)].map((match) => match[1]);
  }

  test('the presets it can send are all defined by the style', async () => {
    const response = await fetchWithTimeout(
      `https://api.mapbox.com/styles/v1/${styleUri.slice('mapbox://styles/'.length)}` +
        `?access_token=${token}`,
    );
    assert.equal(response.status, 200);
    const schema = (await response.json()).schema;
    const allowed = schema?.lightPreset?.values;
    assert.ok(Array.isArray(allowed), 'the style defines no lightPreset values');

    const unknown = presets().filter((preset) => !allowed.includes(preset));
    assert.deepEqual(
      unknown,
      [],
      `map.dart can send lightPreset values the style does not define: ${unknown.join(', ')}`,
    );
  });

  test('a theme change re-sends the colours and redraws the markers', () => {
    // The map is the one surface that cannot follow the theme by rebuilding:
    // its colours live in the native renderer, set once over a platform
    // channel, and its markers are rasterised to PNG bytes before being handed
    // over. Without this the app switched to light and left a dark basemap
    // with dark-drawn pins on it.
    const text = source();
    const from = text.indexOf('void didChangeDependencies()');
    assert.ok(from >= 0, 'map.dart does not react to an inherited theme change');
    const body = text.slice(from, text.indexOf('\n  }', from));

    assert.match(body, /Theme\.of\(context\)\.brightness/);
    assert.ok(
      body.includes('_applyStyle()'),
      'a theme change does not re-send the basemap colours',
    );
    assert.ok(
      body.includes('_redraw()'),
      'a theme change does not redraw the markers, which carry the palette ' +
        'baked into their pixels',
    );
  });
});

describe('geocoding and routing', () => {
  const token = envValue('MAPBOX_PUBLIC_TOKEN');
  const geocode = (path, params) =>
    `https://api.mapbox.com/search/geocode/v6/${path}?` +
    new URLSearchParams({ ...params, access_token: token, language: 'en' });

  test('address search returns places with coordinates', async () => {
    // A suggestion is only useful because it carries a position: a rider has to
    // arrive at the place, not at a string.
    const response = await fetchWithTimeout(
      geocode('forward', {
        q: 'Osu',
        country: 'gh',
        proximity: '-0.1969,5.556',
        limit: '5',
      }),
    );
    assert.equal(response.status, 200);

    const body = await response.json();
    assert.ok(body.features?.length > 0, 'No results for Osu.');

    for (const feature of body.features) {
      const props = feature.properties;
      assert.ok(
        props.full_address || props.name,
        'A result had nothing to show the user.',
      );
      assert.ok(
        Number.isFinite(props.coordinates?.latitude) &&
          Number.isFinite(props.coordinates?.longitude),
        'A result had no usable coordinates.',
      );
    }
  });

  test('search is biased to Ghana', async () => {
    // Without the country filter a short query is resolved globally, and
    // "Labone" or "Ring Road" can land on another continent.
    const response = await fetchWithTimeout(
      geocode('forward', {
        q: 'Ring Road',
        country: 'gh',
        proximity: '-0.1969,5.556',
        limit: '5',
      }),
    );
    const body = await response.json();

    for (const feature of body.features ?? []) {
      const country = feature.properties.context?.country?.name;
      assert.equal(
        country,
        'Ghana',
        `a result was in ${country} despite the country filter`,
      );
    }
  });

  test('reverse geocoding names a point', async () => {
    const response = await fetchWithTimeout(
      geocode('reverse', { longitude: '-0.187', latitude: '5.6037', limit: '1' }),
    );
    assert.equal(response.status, 200);

    const body = await response.json();
    assert.ok(body.features?.length > 0, 'A point in Accra resolved to nothing.');

    const props = body.features[0].properties;
    assert.ok(
      props.full_address || props.name,
      'A reverse lookup produced no label to confirm a pin with.',
    );
    // Worth stating plainly: coverage here is often place level rather than
    // street level, so the label confirms the pin is in the right area. The
    // exact spot is the coordinate, and the landmark the customer types is what
    // the rider navigates by.
    assert.ok(
      props.coordinates?.latitude && props.coordinates?.longitude,
      'A reverse lookup returned no coordinates.',
    );
  });

  test('routing returns everything the navigation banner needs', async () => {
    // One request has to carry the whole navigation experience, because asking
    // for geometry, manoeuvres, voice and traffic separately would be four
    // round trips per route on connections where one is already slow.
    const token = envValue('MAPBOX_PUBLIC_TOKEN');
    const url =
      'https://api.mapbox.com/directions/v5/mapbox/driving-traffic/' +
      '-0.187,5.6037;-0.1969,5.556' +
      '?overview=full&geometries=polyline6&steps=true' +
      '&banner_instructions=true&voice_instructions=true&voice_units=metric' +
      `&annotations=congestion&language=en&access_token=${token}`;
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

    const steps = route.legs?.[0]?.steps;
    assert.ok(steps?.length > 0, 'No steps, so the rider gets no guidance.');

    // A step without a typed manoeuvre cannot be given an arrow.
    assert.ok(steps[0].maneuver?.type, 'First step had no manoeuvre type.');
    assert.ok(
      steps[0].bannerInstructions?.[0]?.primary?.text,
      'No banner instruction, so the navigation banner would be blank.',
    );
    assert.ok(
      steps[0].voiceInstructions?.[0]?.announcement,
      'No voice instruction, so there is nothing to speak.',
    );

    // duration_typical is what makes "slower than usual" possible. It is only
    // returned by driving-traffic, so losing it would silently remove that.
    assert.ok(
      typeof route.duration_typical === 'number',
      'No duration_typical, so delay cannot be reported.',
    );

    // Congestion coverage is partial in Ghana, so the array has to exist while
    // its contents may legitimately be "unknown" throughout. The app colours
    // unknown segments with the brand colour rather than a dead grey.
    const congestion = route.legs[0].annotation?.congestion;
    assert.ok(Array.isArray(congestion), 'No congestion annotation returned.');
    assert.ok(congestion.length > 0, 'Congestion annotation was empty.');
  });
});

import { describe, expect, test } from 'vitest';

import { parsePoint } from './geo';

/**
 * The hex below is a real row taken from the database, not a constructed one.
 * A test that builds its own input proves only that the builder and the parser
 * agree, which is exactly how the apps came to parse a format the server never
 * sends.
 */
const REAL_ROW = '0101000020E6100000625D26D41DD5C8BF144D56FB2A571640';

describe('parsePoint', () => {
  test('decodes the EWKB hex a geography column returns', () => {
    const point = parsePoint(REAL_ROW);
    expect(point).not.toBeNull();
    expect(point!.lat).toBeCloseTo(5.585125, 5);
    expect(point!.lng).toBeCloseTo(-0.194004, 5);
  });

  test('is not the Accra fallback the apps were falling through to', () => {
    const point = parsePoint(REAL_ROW)!;
    expect(point.lat).not.toBeCloseTo(5.556, 3);
    expect(point.lng).not.toBeCloseTo(-0.1969, 3);
  });

  test('returns null rather than inventing a position', () => {
    expect(parsePoint(null)).toBeNull();
    expect(parsePoint(undefined)).toBeNull();
    expect(parsePoint(42)).toBeNull();
    expect(parsePoint('')).toBeNull();
    expect(parsePoint('not hex at all')).toBeNull();
    // Truncated, so the doubles are not there to read.
    expect(parsePoint('0101000020E610')).toBeNull();
    // Odd length cannot be whole bytes.
    expect(parsePoint('0101000020E6100000625D26D41DD5C8BF144D56FB2A57164')).toBeNull();
  });

  test('rejects a point outside the possible range', () => {
    // Longitude 500 degrees: a decode that produced this would put a marker in
    // the sea and look like a data problem rather than a parsing one.
    const absurd = '0101000020E6100000000000000000804000000000008056C0';
    expect(parsePoint(absurd)).toBeNull();
  });
});

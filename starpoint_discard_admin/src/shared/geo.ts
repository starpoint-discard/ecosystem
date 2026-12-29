/**
 * Decodes a PostGIS point as PostgREST actually returns it.
 *
 * A geography column comes back as EWKB hex, `0101000020E6100000...`, not as
 * GeoJSON and not as the EWKT the clients write. The Flutter apps parsed only
 * the text forms, so every pickup silently fell back to a hardcoded Accra point
 * about three kilometres from where it really was. The console has to read the
 * same column, so it decodes the same format, and it does it here rather than
 * in a component so there is one implementation to be right.
 *
 * Layout: one byte of endianness, a four byte type whose high bits flag an
 * embedded SRID, that SRID, then longitude and latitude as doubles.
 */
export type Point = { lat: number; lng: number };

export function parsePoint(value: unknown): Point | null {
  if (!value || typeof value !== 'string') return null;
  const hex = value.trim();

  // 21 bytes at minimum: 1 + 4 + 4 + 16.
  if (hex.length < 42 || hex.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(hex)) {
    return null;
  }

  const bytes = new Uint8Array(hex.length / 2);
  for (let i = 0; i < bytes.length; i += 1) {
    bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }

  const view = new DataView(bytes.buffer);
  if (bytes[0] !== 0 && bytes[0] !== 1) return null;
  const little = bytes[0] === 1;

  const type = view.getUint32(1, little);
  // Only a single point is decoded; it is the only geometry stored here.
  if ((type & 0xff) !== 1) return null;

  const offset = (type & 0x20000000) !== 0 ? 9 : 5;
  if (bytes.length < offset + 16) return null;

  const lng = view.getFloat64(offset, little);
  const lat = view.getFloat64(offset + 8, little);

  // A decoded accident is worse than a missing point: the caller can leave a
  // marker off the map, but it cannot tell that a plausible one is wrong.
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  return { lat, lng };
}

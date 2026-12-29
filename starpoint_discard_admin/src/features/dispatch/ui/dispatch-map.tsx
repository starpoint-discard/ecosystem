'use client';

import { useEffect, useMemo, useState } from 'react';
import Map, { Marker, NavigationControl, Popup } from 'react-map-gl/mapbox';
import 'mapbox-gl/dist/mapbox-gl.css';

import { parsePoint, type Point } from '@/shared/geo';
import { Badge, money } from '@/shared/ui/primitives';
import { cn } from '@/shared/ui/cn';

export type DispatchPickup = {
  id: string;
  reference: string;
  status: string;
  total_price: number | string | null;
  location: string | null;
  scheduled_for: string | null;
  rider_id: string | null;
};

export type DispatchRider = {
  id: string;
  is_online: boolean;
  status: string;
  last_location: string | null;
  last_seen_at: string | null;
  name: string | null;
};

type Pin =
  | { kind: 'pickup'; point: Point; data: DispatchPickup }
  | { kind: 'rider'; point: Point; data: DispatchRider };

/** Accra, which is where the service runs. */
const DEFAULT_VIEW = { longitude: -0.1969, latitude: 5.556, zoom: 11.5 };

/**
 * Whether the console is currently dark.
 *
 * The map is the one part of this console that cannot be themed with a CSS
 * variable: Mapbox loads a whole style document by URL, so the basemap has to
 * be told in JavaScript. It was pinned to `dark-v11`, which left a black map
 * sitting in the middle of a white page for any operator on a light desktop.
 *
 * Reads the same two sources the stylesheet does, in the same order: an
 * explicit data-theme first, then the operating system. Watching both means the
 * map follows a toggle click and a system change, rather than only a reload.
 */
function useIsDark() {
  const [isDark, setIsDark] = useState(true);

  useEffect(() => {
    const media = window.matchMedia('(prefers-color-scheme: dark)');
    const root = document.documentElement;
    const resolve = () => {
      const explicit = root.getAttribute('data-theme');
      setIsDark(explicit ? explicit === 'dark' : media.matches);
    };

    resolve();
    media.addEventListener('change', resolve);
    // The toggle sets and removes the attribute, so the attribute itself is
    // what has to be observed. There is no event for it.
    const observer = new MutationObserver(resolve);
    observer.observe(root, { attributeFilter: ['data-theme'] });

    return () => {
      media.removeEventListener('change', resolve);
      observer.disconnect();
    };
  }, []);

  return isDark;
}

const STATUS_TONE: Record<string, string> = {
  pending: 'bg-warning',
  claimed: 'bg-info',
  en_route: 'bg-info',
  arrived: 'bg-info',
  collecting: 'bg-info',
};

/**
 * Where the work is, and who is near it.
 *
 * The console has never had a map. Pickups were a filterable table, which
 * answers "what is outstanding" and cannot answer "is anybody near Dansoman",
 * which is the question dispatch actually asks.
 *
 * It only became possible with migration 0021: `pickup_routes` and
 * `trip_progress` were participants-only, so nobody running the service could
 * see a rider's position at all.
 */
export function DispatchMap({
  pickups,
  riders,
  token,
}: {
  pickups: DispatchPickup[];
  riders: DispatchRider[];
  token: string;
}) {
  const [selected, setSelected] = useState<Pin | null>(null);
  const [showRiders, setShowRiders] = useState(true);
  const isDark = useIsDark();

  const pins = useMemo<Pin[]>(() => {
    const out: Pin[] = [];
    for (const pickup of pickups) {
      const point = parsePoint(pickup.location);
      // A row whose point will not decode is left off rather than dropped at a
      // default, which would put it somewhere real and wrong.
      if (point) out.push({ kind: 'pickup', point, data: pickup });
    }
    for (const rider of riders) {
      const point = parsePoint(rider.last_location);
      if (point) out.push({ kind: 'rider', point, data: rider });
    }
    return out;
  }, [pickups, riders]);

  if (!token) {
    return (
      <div className="rounded-card border border-border bg-surface p-6 text-sm text-text-secondary">
        NEXT_PUBLIC_MAPBOX_TOKEN is not set, so the map cannot load. The lists
        below still work.
      </div>
    );
  }

  const visible = pins.filter((pin) => showRiders || pin.kind === 'pickup');

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3 text-xs text-text-secondary">
        <span className="inline-flex items-center gap-2">
          <span className="size-3 rounded-pill bg-warning" /> waiting
        </span>
        <span className="inline-flex items-center gap-2">
          <span className="size-3 rounded-pill bg-info" /> in progress
        </span>
        <span className="inline-flex items-center gap-2">
          <span className="size-3 rounded-pill bg-primary" /> rider online
        </span>
        <label className="ml-auto inline-flex items-center gap-2">
          <input
            type="checkbox"
            checked={showRiders}
            onChange={(event) => setShowRiders(event.target.checked)}
          />
          Show riders
        </label>
      </div>

      <div className="h-[32rem] overflow-hidden rounded-card border border-border">
        <Map
          mapboxAccessToken={token}
          initialViewState={DEFAULT_VIEW}
          mapStyle={
            isDark
              ? 'mapbox://styles/mapbox/dark-v11'
              : 'mapbox://styles/mapbox/light-v11'
          }
          style={{ width: '100%', height: '100%' }}
        >
          <NavigationControl position="top-right" />

          {visible.map((pin) => (
            <Marker
              key={`${pin.kind}-${pin.data.id}`}
              longitude={pin.point.lng}
              latitude={pin.point.lat}
              anchor="center"
              onClick={(event) => {
                // Without this the map treats the click as a background tap and
                // closes the popup in the same gesture that opened it.
                event.originalEvent.stopPropagation();
                setSelected(pin);
              }}
            >
              <button
                type="button"
                aria-label={
                  pin.kind === 'pickup'
                    ? `Pickup ${pin.data.reference}`
                    : `Rider ${pin.data.name ?? pin.data.id}`
                }
                className={cn(
                  'block size-4 rounded-pill border-2 border-background shadow',
                  pin.kind === 'rider'
                    ? 'bg-primary'
                    : (STATUS_TONE[pin.data.status] ?? 'bg-text-tertiary'),
                )}
              />
            </Marker>
          ))}

          {selected && (
            <Popup
              longitude={selected.point.lng}
              latitude={selected.point.lat}
              anchor="bottom"
              onClose={() => setSelected(null)}
              closeOnClick={false}
            >
              {/* Mapbox draws the popup's own sheet, which is white, so the
                  text in it was forced to black and the popup stayed light in
                  dark mode. Painting our own surface over it lets the popup
                  take the theme like everything else. */}
              <div className="-m-1 min-w-44 space-y-1 rounded-control bg-surface-raised p-2 text-xs text-text-primary">
                {selected.kind === 'pickup' ? (
                  <>
                    <p className="font-semibold">{selected.data.reference}</p>
                    <Badge value={selected.data.status} />
                    <p>{money(selected.data.total_price)}</p>
                    <a
                      href={`/pickups?focus=${selected.data.id}`}
                      className="underline"
                    >
                      Open pickup
                    </a>
                  </>
                ) : (
                  <>
                    <p className="font-semibold">
                      {selected.data.name ?? 'Rider'}
                    </p>
                    <Badge value={selected.data.status} />
                    <p>{selected.data.is_online ? 'Online' : 'Offline'}</p>
                  </>
                )}
              </div>
            </Popup>
          )}
        </Map>
      </div>

      <p className="text-xs text-text-tertiary">
        {visible.length} of {pickups.length + riders.length} records have a
        usable position. Rows whose point cannot be read are left off rather than
        placed at a default.
      </p>
    </div>
  );
}

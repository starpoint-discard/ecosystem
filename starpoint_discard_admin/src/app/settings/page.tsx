import { Card, PageHeader, Table, Row, Cell } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import {
  EditSettingButton,
  type SettingKind,
} from '@/features/settings/ui/edit-setting-button';

export const dynamic = 'force-dynamic';

/**
 * How each key is presented and validated.
 *
 * Declared here rather than inferred from the stored value, because the type
 * alone does not say that a commission is a fraction shown as a percentage, or
 * that a radius is in metres. Anything not listed still renders and is editable
 * as text, so adding a key to the database does not make this page hide it.
 */
const KEYS: Record<string, { label: string; kind: SettingKind; unit?: string; warn?: string }> = {
  rider_commission_rate: {
    label: 'Platform commission',
    kind: 'rate',
    unit: '%',
    warn: 'Sets what every rider is paid on every completed job. Already banked earnings are not recalculated.',
  },
  search_radius_metres: {
    label: 'Job search radius',
    kind: 'number',
    unit: 'm',
    warn: 'Riders see no work beyond this. Too small and jobs sit unclaimed.',
  },
  average_speed_kph: { label: 'Assumed city speed', kind: 'number', unit: 'km/h' },
  route_detour_factor: { label: 'Route detour factor', kind: 'number' },
  min_pickup_notice_minutes: { label: 'Minimum booking notice', kind: 'number', unit: 'min' },
  support_phone: { label: 'Support phone', kind: 'text' },
  support_email: { label: 'Support email', kind: 'text' },
  currency: { label: 'Currency', kind: 'text', warn: 'Prices are stored as plain numbers. Changing this relabels them, it does not convert them.' },
};

type SettingRow = {
  key: string;
  value: { value: string | number } | null;
  description: string | null;
};

function present(key: string, raw: string | number, kind: SettingKind, unit?: string) {
  if (kind === 'rate') return `${(Number(raw) * 100).toFixed(1)}%`;
  return unit ? `${raw} ${unit}` : String(raw);
}

export default async function SettingsPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const { data, error } = await supabase
    .from('app_settings')
    .select('key, value, description')
    .order('key');

  const settings = (data ?? []) as SettingRow[];

  return (
    <>
      <PageHeader
        title="Settings"
        description="The values both apps read at runtime. These were reachable only by writing SQL."
      />

      <Card title="Operational settings">
        {error ? (
          <p className="text-sm text-danger">Could not load settings: {error.message}</p>
        ) : (
          <Table
            headers={['Setting', 'Value', 'What it does', '']}
            empty="No settings are configured."
          >
            {settings.map((row) => {
              const meta = KEYS[row.key] ?? { label: row.key, kind: 'text' as SettingKind };
              const raw = row.value?.value ?? '';
              return (
                <Row key={row.key}>
                  <Cell>
                    <p className="font-medium">{meta.label}</p>
                    <p className="font-mono text-xs text-text-tertiary">{row.key}</p>
                  </Cell>
                  <Cell>
                    <span className="font-semibold tabular-nums">
                      {present(row.key, raw as string | number, meta.kind, meta.unit)}
                    </span>
                  </Cell>
                  <Cell muted>
                    <p>{row.description}</p>
                    {meta.warn && (
                      <p className="mt-1 text-xs text-warning">{meta.warn}</p>
                    )}
                  </Cell>
                  <Cell>
                    <EditSettingButton
                      settingKey={row.key}
                      value={raw as string | number}
                      kind={meta.kind}
                      label={meta.label}
                      description={row.description ?? undefined}
                    />
                  </Cell>
                </Row>
              );
            })}
          </Table>
        )}
      </Card>
    </>
  );
}

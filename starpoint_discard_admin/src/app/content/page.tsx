import { Card, PageHeader, Table, Row, Cell, money } from '@/shared/ui/primitives';
import { createClient, getCurrentProfile } from '@/shared/supabase/server';
import { Forbidden } from '@/shared/ui/forbidden';
import { EditContentButton } from '@/features/content/ui/edit-content-button';
import { EditPriceButton } from '@/features/content/ui/edit-price-button';
import {
  CreateCatalogueRow,
  RetireCatalogueRow,
  type CatalogueTable,
} from '@/features/content/ui/catalogue-admin';

export const dynamic = 'force-dynamic';

export default async function ContentPage() {
  const profile = await getCurrentProfile();
  if (profile?.role !== 'admin' || !profile.is_active) return <Forbidden />;

  const supabase = await createClient();
  const [pages, wasteTypes, binSizes, addons, plans, audit] = await Promise.all([
    supabase.from('content_pages').select('slug, title, body, audience, version').order('slug'),
    supabase.from('waste_types').select('id, slug, name, base_price, is_active').order('sort_order'),
    supabase.from('bin_sizes').select('id, slug, name, price_multiplier, is_active').order('sort_order'),
    supabase.from('service_addons').select('id, slug, name, price, is_active').order('sort_order'),
    supabase.from('subscription_plans').select('id, slug, name, price, pickups_included, is_active').order('sort_order'),
    supabase
      .from('admin_audit_logs')
      .select('id, action, entity_type, entity_id, created_at, profiles(full_name)')
      .order('created_at', { ascending: false })
      .limit(25),
  ]);

  return (
    <>
      <PageHeader
        title="Content and pricing"
        description="What the apps show and what a pickup costs. Changes take effect immediately."
      />

      <Card title="Pricing" className="mb-6">
        <p className="mb-4 text-sm text-text-secondary">
          A pickup costs the waste type base price multiplied by the bin size, plus any
          add ons. The apps never compute this; they ask the database.
        </p>
        <div className="mb-4 flex flex-wrap gap-2">
          {([
            ['waste_types', 'waste type'],
            ['bin_sizes', 'bin size'],
            ['service_addons', 'add-on'],
            ['subscription_plans', 'plan'],
          ] as Array<[CatalogueTable, string]>).map(([table, label]) => (
            <span key={table} className="inline-flex items-center gap-2">
              <span className="text-xs text-text-tertiary">{label}</span>
              <CreateCatalogueRow table={table} />
            </span>
          ))}
        </div>
        <Table headers={['Type', 'Item', 'Value', 'Active', 'Edit', '']}>
          {(wasteTypes.data ?? []).map((row) => (
            <Row key={row.id}>
              <Cell muted>Waste type</Cell>
              <Cell>{row.name}</Cell>
              <Cell>{money(row.base_price)}</Cell>
              <Cell muted>{row.is_active ? 'Yes' : 'No'}</Cell>
              <Cell>
                <EditPriceButton
                  table="waste_types"
                  id={row.id}
                  column="base_price"
                  current={Number(row.base_price)}
                  label={row.name}
                />
              </Cell>
              <Cell>
                <RetireCatalogueRow
                  table="waste_types"
                  id={row.id}
                  name={row.name}
                  isActive={row.is_active}
                />
              </Cell>
            </Row>
          ))}
          {(binSizes.data ?? []).map((row) => (
            <Row key={row.id}>
              <Cell muted>Bin size</Cell>
              <Cell>{row.name}</Cell>
              <Cell>{Number(row.price_multiplier).toFixed(3)}x</Cell>
              <Cell muted>{row.is_active ? 'Yes' : 'No'}</Cell>
              <Cell>
                <EditPriceButton
                  table="bin_sizes"
                  id={row.id}
                  column="price_multiplier"
                  current={Number(row.price_multiplier)}
                  label={row.name}
                />
              </Cell>
              <Cell>
                <RetireCatalogueRow
                  table="bin_sizes"
                  id={row.id}
                  name={row.name}
                  isActive={row.is_active}
                />
              </Cell>
            </Row>
          ))}
          {(addons.data ?? []).map((row) => (
            <Row key={row.id}>
              <Cell muted>Add on</Cell>
              <Cell>{row.name}</Cell>
              <Cell>{money(row.price)}</Cell>
              <Cell muted>{row.is_active ? 'Yes' : 'No'}</Cell>
              <Cell>
                <EditPriceButton
                  table="service_addons"
                  id={row.id}
                  column="price"
                  current={Number(row.price)}
                  label={row.name}
                />
              </Cell>
              <Cell>
                <RetireCatalogueRow
                  table="service_addons"
                  id={row.id}
                  name={row.name}
                  isActive={row.is_active}
                />
              </Cell>
            </Row>
          ))}
          {(plans.data ?? []).map((row) => (
            <Row key={row.id}>
              <Cell muted>Plan</Cell>
              <Cell>{row.name}</Cell>
              <Cell>{money(row.price)}</Cell>
              <Cell muted>{row.is_active ? 'Yes' : 'No'}</Cell>
              <Cell>
                <EditPriceButton
                  table="subscription_plans"
                  id={row.id}
                  column="price"
                  current={Number(row.price)}
                  label={row.name}
                />
              </Cell>
              <Cell>
                <RetireCatalogueRow
                  table="subscription_plans"
                  id={row.id}
                  name={row.name}
                  isActive={row.is_active}
                />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>

      <Card title="Pages" className="mb-6">
        <p className="mb-4 text-sm text-text-secondary">
          Legal and help copy shown in both apps. Editing here takes effect without
          shipping a release.
        </p>
        <Table headers={['Slug', 'Title', 'Audience', 'Version', 'Edit']}>
          {(pages.data ?? []).map((page) => (
            <Row key={page.slug}>
              <Cell muted>{page.slug}</Cell>
              <Cell>{page.title}</Cell>
              <Cell muted>{page.audience}</Cell>
              <Cell muted>{page.version}</Cell>
              <Cell>
                <EditContentButton slug={page.slug} title={page.title} body={page.body} />
              </Cell>
            </Row>
          ))}
        </Table>
      </Card>

      <Card title="Recent administrator actions">
        <p className="mb-4 text-sm text-text-secondary">
          Written by the database, not by this console, and not editable by anyone.
        </p>
        <Table headers={['When', 'Who', 'Action', 'Entity']} empty="Nothing recorded yet.">
          {(audit.data ?? []).map((entry) => (
            <Row key={entry.id}>
              <Cell muted>{new Date(entry.created_at).toLocaleString('en-GB')}</Cell>
              <Cell muted>
                {/* PostgREST types an embedded relation as an array even when
                    the foreign key makes it at most one row. */}
                {(entry.profiles as unknown as { full_name: string } | null)?.full_name ??
                  'System'}
              </Cell>
              <Cell>{entry.action}</Cell>
              <Cell muted>{entry.entity_type}</Cell>
            </Row>
          ))}
        </Table>
      </Card>
    </>
  );
}

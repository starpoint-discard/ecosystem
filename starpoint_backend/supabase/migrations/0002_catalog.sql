-- Service catalogue and editable content.
--
-- Pricing lives here rather than in the apps so a rate change is a data change,
-- and so a client can never quote itself a price. Everything in this migration
-- is world readable but admin writable.

-- ---------------------------------------------------------------------------
-- Waste types, matching the four streams on the Figma "Waste Types" screen
-- ---------------------------------------------------------------------------

create table public.waste_types (
  id            uuid primary key default extensions.gen_random_uuid(),
  slug          text not null unique,
  name          text not null,
  description   text not null default '',
  -- Hex tint used by both apps so a stream looks identical everywhere.
  accent_color  text not null,
  base_price    numeric(10, 2) not null default 0,
  sort_order    int not null default 0,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  constraint waste_types_accent_hex check (accent_color ~ '^#[0-9a-f]{6}$'),
  constraint waste_types_base_price_non_negative check (base_price >= 0)
);

create trigger waste_types_set_updated_at
  before update on public.waste_types
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Bin sizes
-- ---------------------------------------------------------------------------

create table public.bin_sizes (
  id             uuid primary key default extensions.gen_random_uuid(),
  slug           text not null unique,
  name           text not null,
  capacity_litres int not null,
  -- Multiplies the waste type base price, so adding a size needs no code change.
  price_multiplier numeric(6, 3) not null default 1,
  sort_order     int not null default 0,
  is_active      boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint bin_sizes_capacity_positive check (capacity_litres > 0),
  constraint bin_sizes_multiplier_positive check (price_multiplier > 0)
);

create trigger bin_sizes_set_updated_at
  before update on public.bin_sizes
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Optional extras, for example the "Pick and Wash" option in the Figma flow
-- ---------------------------------------------------------------------------

create table public.service_addons (
  id          uuid primary key default extensions.gen_random_uuid(),
  slug        text not null unique,
  name        text not null,
  description text not null default '',
  price       numeric(10, 2) not null default 0,
  sort_order  int not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),

  constraint service_addons_price_non_negative check (price >= 0)
);

create trigger service_addons_set_updated_at
  before update on public.service_addons
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Subscription plans
-- ---------------------------------------------------------------------------

create table public.subscription_plans (
  id                uuid primary key default extensions.gen_random_uuid(),
  slug              text not null unique,
  name              text not null,
  description       text not null default '',
  price             numeric(10, 2) not null,
  billing_interval  text not null default 'month',
  pickups_included  int not null default 0,
  features          jsonb not null default '[]'::jsonb,
  sort_order        int not null default 0,
  is_active         boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),

  constraint subscription_plans_price_non_negative check (price >= 0),
  constraint subscription_plans_interval check (billing_interval in ('week', 'month', 'quarter', 'year')),
  constraint subscription_plans_pickups_non_negative check (pickups_included >= 0)
);

create trigger subscription_plans_set_updated_at
  before update on public.subscription_plans
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Editable content: Learn More, About Us, legal pages, waste type detail
-- ---------------------------------------------------------------------------

create table public.content_pages (
  id           uuid primary key default extensions.gen_random_uuid(),
  slug         text not null unique,
  title        text not null,
  body         text not null default '',
  -- Which app surfaces this page, so one table serves both without leaking
  -- rider-only content into the customer app.
  audience     text not null default 'all',
  version      int not null default 1,
  is_published boolean not null default true,
  updated_by   uuid references public.profiles (id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),

  constraint content_pages_audience check (audience in ('all', 'user', 'rider'))
);

create trigger content_pages_set_updated_at
  before update on public.content_pages
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Operational settings, read by every client
-- ---------------------------------------------------------------------------

create table public.app_settings (
  key         text primary key,
  value       jsonb not null,
  description text not null default '',
  updated_by  uuid references public.profiles (id) on delete set null,
  updated_at  timestamptz not null default now()
);

create trigger app_settings_set_updated_at
  before update on public.app_settings
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Row level security
--
-- The catalogue is public reference data: any signed in client may read the
-- active rows, and only an admin may write. Writing is what a client must never
-- do here, since these rows determine what a pickup costs.
-- ---------------------------------------------------------------------------

alter table public.waste_types        enable row level security;
alter table public.bin_sizes          enable row level security;
alter table public.service_addons     enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.content_pages      enable row level security;
alter table public.app_settings       enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['waste_types', 'bin_sizes', 'service_addons', 'subscription_plans']
  loop
    execute format($f$
      create policy %1$s_read_active on public.%1$s
        for select to authenticated
        using (is_active or public.is_admin());

      create policy %1$s_admin_write on public.%1$s
        for all to authenticated
        using (public.is_admin())
        with check (public.is_admin());
    $f$, t);
  end loop;
end;
$$;

create policy content_pages_read_published on public.content_pages
  for select to authenticated
  using (
    (is_published and (audience = 'all' or audience = public.current_role_name()::text))
    or public.is_admin()
  );

create policy content_pages_admin_write on public.content_pages
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy app_settings_read on public.app_settings
  for select to authenticated
  using (true);

create policy app_settings_admin_write on public.app_settings
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

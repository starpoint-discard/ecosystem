-- Notifications, the Report an Issue form, in-pickup messaging and the admin
-- audit log.

-- ---------------------------------------------------------------------------
-- Notifications
--
-- Persisted rather than fired and forgotten, so the notification centre in both
-- apps has real history and delivery does not depend on a push service being
-- reachable. Supabase Realtime pushes new rows to a connected client.
-- ---------------------------------------------------------------------------

create table public.notifications (
  id         uuid primary key default extensions.gen_random_uuid(),
  user_id    uuid not null references public.profiles (id) on delete cascade,
  title      text not null,
  body       text not null default '',
  category   text not null default 'general',
  -- Where tapping the notification should land, for example a pickup id.
  data       jsonb not null default '{}'::jsonb,
  read_at    timestamptz,
  created_at timestamptz not null default now(),

  constraint notifications_category check (
    category in ('general', 'pickup', 'payment', 'subscription', 'account', 'promo')
  )
);

create index notifications_user_idx on public.notifications (user_id, created_at desc);
create index notifications_unread_idx on public.notifications (user_id) where read_at is null;

-- ---------------------------------------------------------------------------
-- Report an Issue form (RIF), present in both apps
-- ---------------------------------------------------------------------------

create table public.issue_reports (
  id         uuid primary key default extensions.gen_random_uuid(),
  reference  text not null unique,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  pickup_id  uuid references public.pickup_requests (id) on delete set null,
  subject    text not null default '',
  body       text not null,
  status     public.issue_status not null default 'open',
  attachment_paths text[] not null default '{}',
  assigned_to uuid references public.profiles (id) on delete set null,
  resolution  text,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  constraint issue_reports_body_not_blank check (length(btrim(body)) > 0)
);

create index issue_reports_user_idx on public.issue_reports (user_id, created_at desc);
create index issue_reports_open_idx on public.issue_reports (status, created_at)
  where status in ('open', 'in_progress');

create trigger issue_reports_set_updated_at
  before update on public.issue_reports
  for each row execute function public.set_updated_at();

create or replace function public.generate_issue_reference()
returns trigger
language plpgsql
as $$
begin
  if new.reference is null or new.reference = '' then
    new.reference := 'RIF-' || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 6));
  end if;
  return new;
end;
$$;

create trigger issue_reports_generate_reference
  before insert on public.issue_reports
  for each row execute function public.generate_issue_reference();

-- A reporter may add detail but must not close their own ticket or reassign it.
create or replace function public.guard_issue_fields()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.status is distinct from old.status
     or new.assigned_to is distinct from old.assigned_to
     or new.resolution is distinct from old.resolution
     or new.resolved_at is distinct from old.resolved_at
  then
    raise exception 'Only support staff can triage an issue'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

create trigger issue_reports_guard_fields
  before update on public.issue_reports
  for each row execute function public.guard_issue_fields();

-- ---------------------------------------------------------------------------
-- Messages between a customer and the rider on a job
-- ---------------------------------------------------------------------------

create table public.messages (
  id         uuid primary key default extensions.gen_random_uuid(),
  pickup_id  uuid not null references public.pickup_requests (id) on delete cascade,
  sender_id  uuid not null references public.profiles (id) on delete cascade,
  body       text not null,
  read_at    timestamptz,
  created_at timestamptz not null default now(),

  constraint messages_body_not_blank check (length(btrim(body)) > 0)
);

create index messages_pickup_idx on public.messages (pickup_id, created_at);

-- ---------------------------------------------------------------------------
-- Admin audit log
--
-- Every privileged mutation lands here. Rows are written by the functions in
-- 0007 and are never updatable or deletable by anyone, which is the only way an
-- audit trail is worth having.
-- ---------------------------------------------------------------------------

create table public.admin_audit_logs (
  id          bigint generated always as identity primary key,
  actor_id    uuid references public.profiles (id) on delete set null,
  action      text not null,
  entity_type text not null,
  entity_id   text,
  before      jsonb,
  after       jsonb,
  created_at  timestamptz not null default now()
);

create index admin_audit_logs_actor_idx on public.admin_audit_logs (actor_id, created_at desc);
create index admin_audit_logs_entity_idx on public.admin_audit_logs (entity_type, entity_id);

create or replace function public.write_audit_log(
  p_action      text,
  p_entity_type text,
  p_entity_id   text default null,
  p_before      jsonb default null,
  p_after       jsonb default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.admin_audit_logs (actor_id, action, entity_type, entity_id, before, after)
  values ((select auth.uid()), p_action, p_entity_type, p_entity_id, p_before, p_after);
end;
$$;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------

alter table public.notifications    enable row level security;
alter table public.issue_reports    enable row level security;
alter table public.messages         enable row level security;
alter table public.admin_audit_logs enable row level security;

-- Notifications are created by triggers and functions running as definer, so a
-- client gets no insert policy: nobody can send themselves a fake notification.
create policy notifications_read_own on public.notifications
  for select to authenticated
  using (user_id = (select auth.uid()));

-- Marking as read is the only mutation a client needs.
create policy notifications_mark_read on public.notifications
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy notifications_admin_all on public.notifications
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

create policy issue_reports_owner_read on public.issue_reports
  for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());

create policy issue_reports_create_own on public.issue_reports
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy issue_reports_owner_update on public.issue_reports
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy issue_reports_admin_all on public.issue_reports
  for all to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- Only the two people on a job can see or add to its conversation, and only
-- while the job is live.
create policy messages_participants_read on public.messages
  for select to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
    )
    or public.is_admin()
  );

create policy messages_participants_send on public.messages
  for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
         and p.status in ('claimed', 'en_route', 'arrived', 'collecting')
    )
  );

create policy messages_mark_read on public.messages
  for update to authenticated
  using (
    exists (
      select 1 from public.pickup_requests p
       where p.id = pickup_id
         and (p.user_id = (select auth.uid()) or p.rider_id = (select auth.uid()))
    )
  );

-- Readable by admins, writable by nobody. write_audit_log runs as definer and
-- bypasses this, which is exactly the point.
create policy admin_audit_logs_admin_read on public.admin_audit_logs
  for select to authenticated
  using (public.is_admin());

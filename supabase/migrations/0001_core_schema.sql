-- Fox Hub base v0: core schema (contract v0.1 sections 3, 4, 6, 7, 8, 10)
-- Only identity, rights, keys, audit, events, daily totals. Modules own their data.

create schema if not exists hub;

create type hub.org_kind   as enum ('group', 'company', 'person');
create type hub.right_action as enum ('view', 'upload', 'create', 'edit', 'approve', 'export', 'admin');
create type hub.right_label  as enum ('normal', 'finance', 'shareholder_only', 'personal');
create type hub.effect       as enum ('allow', 'deny');
create type hub.via          as enum ('screen', 'api', 'mcp', 'system');

-- Group > Company > Site. A "space" is an org of kind person, company or group.
create table hub.orgs (
  id             uuid primary key default gen_random_uuid(),
  kind           hub.org_kind not null,
  name           text not null,
  parent_id      uuid references hub.orgs(id),     -- company -> group (one level)
  rights_version integer not null default 1,        -- bumped on every rights change
  created_at     timestamptz not null default now(),
  constraint parent_is_group check (
    parent_id is null or kind = 'company'
  )
);
create index on hub.orgs (parent_id);

create table hub.sites (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references hub.orgs(id) on delete cascade,
  name       text not null,
  kind       text not null default 'other',        -- restaurant | hotel | other
  created_at timestamptz not null default now()
);
create index on hub.sites (company_id);

create table hub.profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  created_at   timestamptz not null default now()
);

-- Role = bundle of rights. org_id null = ready-made template.
create table hub.roles (
  id             uuid primary key default gen_random_uuid(),
  key            text not null,
  name           text not null,
  org_id         uuid references hub.orgs(id) on delete cascade,
  no_shareholder boolean not null default false,   -- md/manager roles can never carry shareholder_only
  created_at     timestamptz not null default now(),
  unique (org_id, key)
);
create unique index roles_template_key on hub.roles (key) where org_id is null;

-- Right = action : resource : label. Scope comes from the membership.
-- resource 'orders' covers 'orders' and 'orders.*'; '*' covers everything.
create table hub.role_rights (
  role_id  uuid not null references hub.roles(id) on delete cascade,
  action   hub.right_action not null,
  resource text not null,
  label    hub.right_label not null default 'normal',
  primary key (role_id, action, resource, label)
);

-- User in org (or one site) with a role. Time-limited rights end by themselves.
create table hub.memberships (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references hub.profiles(id) on delete cascade,
  org_id     uuid not null references hub.orgs(id) on delete cascade,
  site_id    uuid references hub.sites(id) on delete cascade,
  role_id    uuid not null references hub.roles(id),
  expires_at timestamptz,
  revoked_at timestamptz,
  created_by uuid references hub.profiles(id),
  created_at timestamptz not null default now()
);
create index on hub.memberships (user_id) where revoked_at is null;
create index on hub.memberships (org_id);

-- Extra right or explicit block for one person. Block always wins.
create table hub.user_rights (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references hub.profiles(id) on delete cascade,
  org_id     uuid not null references hub.orgs(id) on delete cascade,
  site_id    uuid references hub.sites(id) on delete cascade,
  action     hub.right_action not null,
  resource   text not null,
  label      hub.right_label not null default 'normal',
  effect     hub.effect not null,
  expires_at timestamptz,
  revoked_at timestamptz,
  created_by uuid references hub.profiles(id),
  created_at timestamptz not null default now()
);
create index on hub.user_rights (user_id) where revoked_at is null;

-- API and MCP keys: one key = one company + listed rights + expiry. Only the hash is stored.
create table hub.api_keys (
  id           uuid primary key default gen_random_uuid(),
  org_id       uuid not null references hub.orgs(id) on delete cascade,
  name         text not null,
  key_prefix   text not null,                      -- first characters, to find the key in the UI
  key_hash     text not null unique,               -- sha256 of the secret
  expires_at   timestamptz not null,               -- no key without an expiry date
  revoked_at   timestamptz,
  last_used_at timestamptz,
  created_by   uuid references hub.profiles(id),
  created_at   timestamptz not null default now()
);
create index on hub.api_keys (org_id);

create table hub.key_rights (
  key_id   uuid not null references hub.api_keys(id) on delete cascade,
  action   hub.right_action not null,
  resource text not null,
  label    hub.right_label not null default 'normal',
  primary key (key_id, action, resource, label)
);

-- Module switch and packages per customer, metering for billing.
create table hub.modules (
  key  text primary key,
  name text not null
);
create table hub.org_modules (
  org_id     uuid not null references hub.orgs(id) on delete cascade,
  module_key text not null references hub.modules(key),
  enabled    boolean not null default true,
  package    text,
  primary key (org_id, module_key)
);
create table hub.usage_records (
  id         bigint generated always as identity primary key,
  org_id     uuid not null references hub.orgs(id) on delete cascade,
  module_key text not null references hub.modules(key),
  metric     text not null,
  quantity   numeric not null,
  at         timestamptz not null default now()
);
create index on hub.usage_records (org_id, module_key, at);

-- Audit log: who, when, which company, action, resource, before/after, via. Append only.
create table hub.audit_log (
  id            bigint generated always as identity primary key,
  at            timestamptz not null default now(),
  org_id        uuid references hub.orgs(id),
  actor_user_id uuid,
  actor_key_id  uuid,
  via           hub.via not null,
  action        text not null,
  resource      text not null,
  resource_id   text,
  label         hub.right_label not null default 'normal',
  before        jsonb,
  after         jsonb
);
create index on hub.audit_log (org_id, at desc);

-- Events: envelope id is unique, so a second delivery does nothing (at least once, no doubles).
create table hub.events (
  id            uuid primary key,
  type          text not null,
  version       integer not null default 1,
  company_id    uuid not null references hub.orgs(id),
  site_id       uuid references hub.sites(id),
  source_module text not null references hub.modules(key),
  occurred_at   timestamptz not null,
  payload       jsonb not null default '{}'::jsonb,
  received_at   timestamptz not null default now()
);
create index on hub.events (company_id, occurred_at desc);
create index on hub.events (type, occurred_at desc);

-- Daily totals: one record per company, site and day. Late data updates the same day.
create table hub.daily_totals (
  company_id    uuid not null references hub.orgs(id),
  site_id       uuid not null references hub.sites(id),
  day           date not null,
  revenue_net   numeric(14,2),
  revenue_gross numeric(14,2),
  orders_count  integer,
  food_cost     numeric(14,2),
  food_cost_pct numeric(6,2),
  labour_cost   numeric(14,2),                     -- total only, never payroll detail
  bills_paid    numeric(14,2),
  bills_unpaid  numeric(14,2),
  cash          numeric(14,2),
  bank          numeric(14,2),
  source_module text not null references hub.modules(key),
  updated_at    timestamptz not null default now(),
  primary key (company_id, site_id, day)
);

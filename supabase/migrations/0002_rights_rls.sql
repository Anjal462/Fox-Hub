-- Fox Hub base v0: right check, triggers, row-level security (contract v0.1 sections 4, 6, 10)

-- ---------------------------------------------------------------- helpers

-- 'orders' covers 'orders' and 'orders.menu'; '*' covers everything.
create function hub.resource_covers(granted text, wanted text)
returns boolean language sql immutable as $$
  select granted = '*' or granted = wanted or starts_with(wanted, granted || '.')
$$;

-- The org itself and its group (rights at group level inherit down to companies).
create function hub.scope_orgs(p_org uuid)
returns uuid[] language sql stable security definer set search_path = hub, pg_temp as $$
  select array_remove(array[p_org, (select parent_id from hub.orgs where id = p_org)], null)
$$;

-- Does the signed-in person hold this right?  Block always wins.
-- Finance, shareholder-only, personal labels and admin actions need MFA (aal2).
create function hub.has_right(
  p_org uuid, p_site uuid, p_action hub.right_action, p_resource text,
  p_label hub.right_label default 'normal')
returns boolean language plpgsql stable security definer set search_path = hub, pg_temp as $$
declare
  uid   uuid := auth.uid();
  chain uuid[];
begin
  if uid is null or p_org is null then return false; end if;
  if p_site is not null and not exists (select 1 from sites s where s.id = p_site and s.company_id = p_org) then
    return false;
  end if;
  if (p_label <> 'normal' or p_action = 'admin') and coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' then
    return false;
  end if;
  chain := scope_orgs(p_org);

  -- explicit block wins over everything
  if exists (
    select 1 from user_rights u
    where u.user_id = uid and u.effect = 'deny' and u.revoked_at is null
      and (u.expires_at is null or u.expires_at > now())
      and u.org_id = any (chain) and (u.site_id is null or u.site_id = p_site)
      and u.action = p_action and u.label = p_label and resource_covers(u.resource, p_resource)
  ) then return false; end if;

  -- role bundle through a membership
  if exists (
    select 1 from memberships m
    join role_rights r on r.role_id = m.role_id
    where m.user_id = uid and m.revoked_at is null
      and (m.expires_at is null or m.expires_at > now())
      and m.org_id = any (chain) and (m.site_id is null or m.site_id = p_site)
      and (r.action = p_action or r.action = 'admin')
      and r.label = p_label and resource_covers(r.resource, p_resource)
  ) then return true; end if;

  -- extra right for one person
  return exists (
    select 1 from user_rights u
    where u.user_id = uid and u.effect = 'allow' and u.revoked_at is null
      and (u.expires_at is null or u.expires_at > now())
      and u.org_id = any (chain) and (u.site_id is null or u.site_id = p_site)
      and (u.action = p_action or u.action = 'admin')
      and u.label = p_label and resource_covers(u.resource, p_resource)
  );
end $$;

-- Same check for an API or MCP key (used by the API with the service role).
-- One key = one company; a key never reaches the group above it.
create function hub.key_has_right(
  p_key uuid, p_org uuid, p_site uuid, p_action hub.right_action, p_resource text,
  p_label hub.right_label default 'normal')
returns boolean language sql stable security definer set search_path = hub, pg_temp as $$
  select exists (
    select 1 from api_keys k
    join key_rights r on r.key_id = k.id
    where k.id = p_key and k.org_id = p_org
      and k.revoked_at is null and k.expires_at > now()
      and (p_site is null or exists (select 1 from sites s where s.id = p_site and s.company_id = p_org))
      and (r.action = p_action or r.action = 'admin')
      and r.label = p_label and resource_covers(r.resource, p_resource)
  )
$$;

-- Member of this org (or its group), optionally limited to one site.
create function hub.is_member(p_org uuid, p_site uuid default null)
returns boolean language sql stable security definer set search_path = hub, pg_temp as $$
  select exists (
    select 1 from memberships m
    where m.user_id = auth.uid() and m.revoked_at is null
      and (m.expires_at is null or m.expires_at > now())
      and m.org_id = any (scope_orgs(p_org))
      and (m.site_id is null or m.site_id = p_site)
  )
$$;

-- ---------------------------------------------------------------- triggers

-- Audit log is append only, for everyone.
create function hub.audit_immutable() returns trigger language plpgsql as $$
begin
  raise exception 'audit_log is append only';
end $$;
create trigger audit_no_change before update or delete on hub.audit_log
  for each row execute function hub.audit_immutable();
create trigger audit_no_truncate before truncate on hub.audit_log
  for each statement execute function hub.audit_immutable();

-- Every right change is logged. Set hub.via to 'screen' | 'api' | 'mcp' | 'system' per request.
create function hub.audit_change() returns trigger
language plpgsql security definer set search_path = hub, pg_temp as $$
declare
  rec  jsonb := to_jsonb(coalesce(new, old));
  oid_ uuid;
begin
  oid_ := (rec ->> 'org_id')::uuid;
  if oid_ is null and rec ? 'key_id' then
    select k.org_id into oid_ from api_keys k where k.id = (rec ->> 'key_id')::uuid;
  end if;
  insert into audit_log (org_id, actor_user_id, via, action, resource, resource_id, before, after)
  values (oid_, auth.uid(),
          coalesce(nullif(current_setting('hub.via', true), ''), 'api')::hub.via,
          lower(tg_op), tg_table_name, coalesce(rec ->> 'id', rec ->> 'key_id'),
          case when tg_op = 'INSERT' then null else to_jsonb(old) - 'key_hash' end,
          case when tg_op = 'DELETE' then null else to_jsonb(new) - 'key_hash' end);
  return coalesce(new, old);
end $$;
create trigger audit_memberships  after insert or update or delete on hub.memberships
  for each row execute function hub.audit_change();
create trigger audit_user_rights  after insert or update or delete on hub.user_rights
  for each row execute function hub.audit_change();
create trigger audit_api_keys     after insert or update or delete on hub.api_keys
  for each row execute function hub.audit_change();
create trigger audit_key_rights   after insert or update or delete on hub.key_rights
  for each row execute function hub.audit_change();

-- Modules compare this number with their last snapshot of the rights.
create function hub.bump_rights() returns trigger
language plpgsql security definer set search_path = hub, pg_temp as $$
declare
  rec jsonb := to_jsonb(coalesce(new, old));
begin
  if tg_table_name = 'role_rights' then
    update orgs set rights_version = rights_version + 1
    where id in (select m.org_id from memberships m where m.role_id = (rec ->> 'role_id')::uuid)
       or parent_id in (select m.org_id from memberships m where m.role_id = (rec ->> 'role_id')::uuid);
  else
    update orgs set rights_version = rights_version + 1
    where id = (rec ->> 'org_id')::uuid or parent_id = (rec ->> 'org_id')::uuid;
  end if;
  return coalesce(new, old);
end $$;
create trigger bump_memberships after insert or update or delete on hub.memberships
  for each row execute function hub.bump_rights();
create trigger bump_user_rights after insert or update or delete on hub.user_rights
  for each row execute function hub.bump_rights();
create trigger bump_role_rights after insert or update or delete on hub.role_rights
  for each row execute function hub.bump_rights();

-- Shareholder-only is never part of MD or manager roles.
create function hub.check_role_right() returns trigger language plpgsql as $$
begin
  if new.label = 'shareholder_only'
     and (select r.no_shareholder from hub.roles r where r.id = new.role_id) then
    raise exception 'role may not carry shareholder_only rights';
  end if;
  return new;
end $$;
create trigger role_right_check before insert or update on hub.role_rights
  for each row execute function hub.check_role_right();

-- A site scope must belong to the org of the same row.
create function hub.check_site_scope() returns trigger language plpgsql as $$
begin
  if new.site_id is not null
     and not exists (select 1 from hub.sites s where s.id = new.site_id and s.company_id = new.org_id) then
    raise exception 'site does not belong to this company';
  end if;
  return new;
end $$;
create trigger membership_site_check before insert or update on hub.memberships
  for each row execute function hub.check_site_scope();
create trigger user_right_site_check before insert or update on hub.user_rights
  for each row execute function hub.check_site_scope();

-- Sites hang under companies only.
create function hub.check_site_company() returns trigger language plpgsql as $$
begin
  if (select kind from hub.orgs where id = new.company_id) <> 'company' then
    raise exception 'a site belongs to a company';
  end if;
  return new;
end $$;
create trigger site_company_check before insert or update on hub.sites
  for each row execute function hub.check_site_company();

-- ---------------------------------------------------------------- privileges

revoke all on all tables in schema hub from public, anon;
grant usage on schema hub to authenticated, service_role;
grant execute on all functions in schema hub to authenticated, service_role;
grant all on all tables in schema hub to service_role;
grant usage, select on all sequences in schema hub to service_role;

grant select on hub.orgs, hub.sites, hub.profiles, hub.roles, hub.role_rights,
                hub.memberships, hub.user_rights, hub.key_rights,
                hub.modules, hub.org_modules, hub.usage_records,
                hub.audit_log, hub.events, hub.daily_totals to authenticated;
-- the key hash is never readable by a person
grant select (id, org_id, name, key_prefix, expires_at, revoked_at, last_used_at, created_by, created_at)
  on hub.api_keys to authenticated;
grant insert, update, delete on hub.memberships, hub.user_rights to authenticated;
grant update (revoked_at) on hub.api_keys to authenticated;

-- ---------------------------------------------------------------- row-level security

alter table hub.orgs          enable row level security;
alter table hub.sites         enable row level security;
alter table hub.profiles      enable row level security;
alter table hub.roles         enable row level security;
alter table hub.role_rights   enable row level security;
alter table hub.memberships   enable row level security;
alter table hub.user_rights   enable row level security;
alter table hub.api_keys      enable row level security;
alter table hub.key_rights    enable row level security;
alter table hub.modules       enable row level security;
alter table hub.org_modules   enable row level security;
alter table hub.usage_records enable row level security;
alter table hub.audit_log     enable row level security;
alter table hub.events        enable row level security;
alter table hub.daily_totals  enable row level security;

create policy orgs_read   on hub.orgs  for select to authenticated using (hub.is_member(id));
create policy sites_read  on hub.sites for select to authenticated using (hub.is_member(company_id, id));

create policy profiles_read on hub.profiles for select to authenticated using (
  id = auth.uid()
  or exists (select 1 from hub.memberships m where m.user_id = profiles.id
             and hub.has_right(m.org_id, m.site_id, 'view', 'users'))
);

-- templates are readable by everyone signed in; company roles by members
create policy roles_read on hub.roles for select to authenticated using (
  org_id is null or hub.is_member(org_id)
);
create policy role_rights_read on hub.role_rights for select to authenticated using (
  exists (select 1 from hub.roles r where r.id = role_rights.role_id)
);

create policy memberships_read  on hub.memberships for select to authenticated using (
  user_id = auth.uid() or hub.has_right(org_id, site_id, 'view', 'users')
);
create policy memberships_write on hub.memberships for all to authenticated
  using (hub.has_right(org_id, site_id, 'admin', 'users'))
  with check (hub.has_right(org_id, site_id, 'admin', 'users'));

create policy user_rights_read  on hub.user_rights for select to authenticated using (
  user_id = auth.uid() or hub.has_right(org_id, site_id, 'view', 'users')
);
create policy user_rights_write on hub.user_rights for all to authenticated
  using (hub.has_right(org_id, site_id, 'admin', 'users'))
  with check (hub.has_right(org_id, site_id, 'admin', 'users'));

create policy api_keys_read   on hub.api_keys  for select to authenticated using (hub.has_right(org_id, null, 'view', 'keys'));
create policy api_keys_revoke on hub.api_keys  for update to authenticated
  using (hub.has_right(org_id, null, 'admin', 'keys'))
  with check (hub.has_right(org_id, null, 'admin', 'keys'));
create policy key_rights_read on hub.key_rights for select to authenticated using (
  exists (select 1 from hub.api_keys k where k.id = key_rights.key_id)
);

create policy modules_read     on hub.modules     for select to authenticated using (true);
create policy org_modules_read on hub.org_modules for select to authenticated using (hub.is_member(org_id));
create policy usage_read       on hub.usage_records for select to authenticated using (
  hub.has_right(org_id, null, 'view', 'billing', 'finance')
);

-- audit entries can contain finance data, so they need MFA
create policy audit_read on hub.audit_log for select to authenticated using (
  hub.has_right(org_id, null, 'view', 'audit', 'finance')
);
create policy events_read on hub.events for select to authenticated using (
  hub.has_right(company_id, site_id, 'view', 'events')
);
create policy daily_totals_read on hub.daily_totals for select to authenticated using (
  hub.has_right(company_id, site_id, 'view', 'reports.daily', 'finance')
);
-- Writes to events, daily_totals, orgs, sites, roles, keys: service role only (through the API).

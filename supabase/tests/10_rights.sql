-- Rights and isolation tests. Run after the stub and the migrations; every check raises on failure.
-- Usage: tests/run.sh
\set ON_ERROR_STOP on
begin;

create schema t;
grant usage on schema t to authenticated;

-- people
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-000000000001', 'owner@test'),
  ('a0000000-0000-0000-0000-000000000002', 'md-a@test'),
  ('a0000000-0000-0000-0000-000000000003', 'manager-a1@test'),
  ('a0000000-0000-0000-0000-000000000004', 'investor-a@test'),
  ('a0000000-0000-0000-0000-000000000005', 'md-b@test');
insert into hub.profiles (id, display_name)
  select id, email from auth.users;

-- group G > companies A and B; A has sites A1 and A2; B has site B1
insert into hub.orgs (id, kind, name, parent_id) values
  ('b0000000-0000-0000-0000-00000000000a', 'group',   'Group G', null);
insert into hub.orgs (id, kind, name, parent_id) values
  ('b0000000-0000-0000-0000-0000000000a1', 'company', 'Company A', 'b0000000-0000-0000-0000-00000000000a'),
  ('b0000000-0000-0000-0000-0000000000b1', 'company', 'Company B', 'b0000000-0000-0000-0000-00000000000a');
insert into hub.sites (id, company_id, name) values
  ('c0000000-0000-0000-0000-0000000000a1', 'b0000000-0000-0000-0000-0000000000a1', 'A1'),
  ('c0000000-0000-0000-0000-0000000000a2', 'b0000000-0000-0000-0000-0000000000a1', 'A2'),
  ('c0000000-0000-0000-0000-0000000000b1', 'b0000000-0000-0000-0000-0000000000b1', 'B1');

-- memberships: owner at group; MD A at company A; manager at site A1; investor A at company A; MD B at company B
insert into hub.memberships (user_id, org_id, site_id, role_id)
select 'a0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000a', null, id from hub.roles where key = 'group_owner' and org_id is null;
insert into hub.memberships (user_id, org_id, site_id, role_id)
select 'a0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-0000000000a1', null, id from hub.roles where key = 'company_md' and org_id is null;
insert into hub.memberships (user_id, org_id, site_id, role_id)
select 'a0000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-0000000000a1', 'c0000000-0000-0000-0000-0000000000a1', id from hub.roles where key = 'site_manager' and org_id is null;
insert into hub.memberships (user_id, org_id, site_id, role_id)
select 'a0000000-0000-0000-0000-000000000004', 'b0000000-0000-0000-0000-0000000000a1', null, id from hub.roles where key = 'investor' and org_id is null;
insert into hub.memberships (user_id, org_id, site_id, role_id)
select 'a0000000-0000-0000-0000-000000000005', 'b0000000-0000-0000-0000-0000000000b1', null, id from hub.roles where key = 'company_md' and org_id is null;

insert into hub.daily_totals (company_id, site_id, day, revenue_net, source_module) values
  ('b0000000-0000-0000-0000-0000000000a1', 'c0000000-0000-0000-0000-0000000000a1', '2026-12-10', 1000, 'orderbell'),
  ('b0000000-0000-0000-0000-0000000000a1', 'c0000000-0000-0000-0000-0000000000a2', '2026-12-10', 2000, 'orderbell'),
  ('b0000000-0000-0000-0000-0000000000b1', 'c0000000-0000-0000-0000-0000000000b1', '2026-12-10', 3000, 'orderbell');

create function t.as_user(uid text, aal text default 'aal2') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'aal', aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function t.back() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', true); end $$;
create function t.check(name text, ok boolean) returns void language plpgsql as $$
begin if not ok then raise exception 'FAILED: %', name; end if; raise notice 'ok: %', name; end $$;



-- 1. Isolation: MD of A sees A, never B
select t.as_user('a0000000-0000-0000-0000-000000000002');
select t.check('MD A sees company A', (select count(*) from hub.orgs where name = 'Company A') = 1);
select t.check('MD A cannot see company B', (select count(*) from hub.orgs where name = 'Company B') = 0);
select t.check('MD A cannot see group', (select count(*) from hub.orgs where name = 'Group G') = 0);
select t.check('MD A sees both sites of A', (select count(*) from hub.sites) = 2);
select t.check('MD A has no right on B', not hub.has_right('b0000000-0000-0000-0000-0000000000b1', null, 'view', 'tasks'));
select t.check('MD A has view tasks in A', hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'view', 'tasks'));
select t.check('MD A sees A daily totals only', (select count(*) from hub.daily_totals) = 2);
select t.back();

-- 2. Group inheritance: owner sees all companies and all totals
select t.as_user('a0000000-0000-0000-0000-000000000001');
select t.check('owner sees group and both companies', (select count(*) from hub.orgs) = 3);
select t.check('owner sees all totals', (select count(*) from hub.daily_totals) = 3);
select t.back();

-- 3. Site scope: manager of A1 does not reach A2
select t.as_user('a0000000-0000-0000-0000-000000000003');
select t.check('manager sees only his site', (select count(*) from hub.sites) = 1);
select t.check('manager can edit orders at A1', hub.has_right('b0000000-0000-0000-0000-0000000000a1', 'c0000000-0000-0000-0000-0000000000a1', 'edit', 'orders'));
select t.check('manager cannot edit orders at A2', not hub.has_right('b0000000-0000-0000-0000-0000000000a1', 'c0000000-0000-0000-0000-0000000000a2', 'edit', 'orders'));
select t.check('manager has no company-wide right', not hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'edit', 'orders'));
select t.check('manager sees no daily totals (no finance right)', (select count(*) from hub.daily_totals) = 0);
select t.back();

-- 4. Investor: reports yes (with MFA), tasks and staff no, nothing without MFA
select t.as_user('a0000000-0000-0000-0000-000000000004');
select t.check('investor sees A totals with MFA', (select count(*) from hub.daily_totals) = 2);
select t.check('investor cannot view tasks', not hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'view', 'tasks'));
select t.check('investor cannot view bills', not hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'view', 'bills', 'finance'));
select t.back();
select t.as_user('a0000000-0000-0000-0000-000000000004', 'aal1');
select t.check('investor sees nothing without MFA', (select count(*) from hub.daily_totals) = 0);
select t.back();

-- 5. Block always wins: block MD A from approving bills, even though the role allows it
insert into hub.user_rights (user_id, org_id, action, resource, label, effect)
values ('a0000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-0000000000a1', 'approve', 'bills', 'finance', 'deny');
select t.as_user('a0000000-0000-0000-0000-000000000002');
select t.check('block wins over role', not hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'approve', 'bills', 'finance'));
select t.check('other bill rights stay', hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'view', 'bills', 'finance'));
select t.back();

-- 6. Shareholder-only is never part of an MD role; MD cannot see it
do $$ begin
  begin
    insert into hub.role_rights (role_id, action, resource, label)
    select id, 'view', 'shareholder', 'shareholder_only' from hub.roles where key = 'company_md' and org_id is null;
    raise exception 'FAILED: md role accepted shareholder_only';
  exception when others then
    if sqlerrm like 'FAILED%' then raise; end if;
    raise notice 'ok: shareholder_only refused for md role';
  end;
end $$;
select t.as_user('a0000000-0000-0000-0000-000000000002');
select t.check('MD has no shareholder data right', not hub.has_right('b0000000-0000-0000-0000-0000000000a1', null, 'view', 'shareholder', 'shareholder_only'));
select t.back();

-- 7. Expired membership gives nothing
update hub.memberships set expires_at = now() - interval '1 minute'
where user_id = 'a0000000-0000-0000-0000-000000000005';
select t.as_user('a0000000-0000-0000-0000-000000000005');
select t.check('expired membership sees nothing', (select count(*) from hub.orgs) = 0);
select t.back();

-- 8. Audit log: right changes are logged, log is append only, MD cannot write events
select t.check('right changes are audited', (select count(*) from hub.audit_log where resource in ('memberships', 'user_rights')) >= 6);
do $$ begin
  begin update hub.audit_log set action = 'x'; raise exception 'FAILED: audit update allowed';
  exception when others then if sqlerrm like 'FAILED%' then raise; end if; raise notice 'ok: audit update refused'; end;
  begin delete from hub.audit_log; raise exception 'FAILED: audit delete allowed';
  exception when others then if sqlerrm like 'FAILED%' then raise; end if; raise notice 'ok: audit delete refused'; end;
end $$;
select t.as_user('a0000000-0000-0000-0000-000000000002');
do $$ begin
  begin
    insert into hub.events (id, type, company_id, source_module, occurred_at)
    values (gen_random_uuid(), 'order.created', 'b0000000-0000-0000-0000-0000000000a1', 'orderbell', now());
    raise exception 'FAILED: person wrote an event';
  exception when others then if sqlerrm like 'FAILED%' then raise; end if; raise notice 'ok: person cannot write events'; end;
end $$;
select t.back();

-- 9. Events are idempotent
insert into hub.events (id, type, company_id, source_module, occurred_at)
values ('d0000000-0000-0000-0000-000000000001', 'order.created', 'b0000000-0000-0000-0000-0000000000a1', 'orderbell', now())
on conflict (id) do nothing;
insert into hub.events (id, type, company_id, source_module, occurred_at)
values ('d0000000-0000-0000-0000-000000000001', 'order.created', 'b0000000-0000-0000-0000-0000000000a1', 'orderbell', now())
on conflict (id) do nothing;
select t.check('same event id stored once', (select count(*) from hub.events) = 1);

-- 10. Keys: one company, listed rights, expiry
insert into hub.api_keys (id, org_id, name, key_prefix, key_hash, expires_at)
values ('e0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000a1', 'orderbell key', 'fxh_1234', 'hash1', now() + interval '90 days');
insert into hub.key_rights (key_id, action, resource, label)
values ('e0000000-0000-0000-0000-000000000001', 'create', 'orders', 'normal');
select t.check('key may create orders in its company', hub.key_has_right('e0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000a1', null, 'create', 'orders'));
select t.check('key may not view bills', not hub.key_has_right('e0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000a1', null, 'view', 'bills', 'finance'));
select t.check('key does not reach company B', not hub.key_has_right('e0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000b1', null, 'create', 'orders'));
update hub.api_keys set revoked_at = now() where id = 'e0000000-0000-0000-0000-000000000001';
select t.check('revoked key has no rights', not hub.key_has_right('e0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-0000000000a1', null, 'create', 'orders'));
select t.check('key hash is not readable by people', not has_column_privilege('authenticated', 'hub.api_keys', 'key_hash', 'select'));

-- 11. Rights version goes up when rights change
select t.check('rights_version bumped', (select rights_version from hub.orgs where name = 'Company A') > 1);

rollback;
\echo ALL TESTS PASSED

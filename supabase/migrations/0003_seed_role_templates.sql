-- Fox Hub base v0: ready-made role templates (rights model, board page "Rights, franchise reporting and DATEV")
-- Platform staff get no default access: 'support' has no rights; access is a time-limited, approved membership or user right.

insert into hub.modules (key, name) values
  ('hub', 'Fox Hub'), ('orderbell', 'OrderBell'), ('cockpit', 'Owner Cockpit'),
  ('foxzeit', 'FoxZeit'), ('foxroomy', 'FoxRoomy'), ('brain', 'Company brain'),
  ('tasks', 'Tasks'), ('belegvorbereitung', 'Bill preparation')
on conflict do nothing;

insert into hub.roles (key, name, no_shareholder) values
  ('group_owner',        'Group owner',          false),
  ('shareholder',        'Shareholder / board',  false),
  ('investor',           'Investor',             true),
  ('franchisor',         'Franchisor',           true),
  ('company_md',         'Company MD',           true),
  ('site_manager',       'Site manager',         true),
  ('accountant',         'Accountant',           true),
  ('tax_adviser_office', 'Tax adviser office',   true),
  ('payroll',            'Payroll',              true),
  ('staff',              'Staff',                true),
  ('auditor',            'Auditor (time-limited)', true),
  ('support',            'Support (no default rights)', true);

with v(role_key, action, resource, label) as (values
  -- Group owner: everything in the companies where he is owner or authorised
  ('group_owner','admin','*','normal'), ('group_owner','admin','*','finance'),
  ('group_owner','admin','*','shareholder_only'), ('group_owner','admin','*','personal'),
  -- Shareholder / board: shareholder-only data and all reports of its companies, no staff personal data
  ('shareholder','view','*','normal'), ('shareholder','view','reports','finance'),
  ('shareholder','view','shareholder','shareholder_only'),
  -- Investor: reports only, no raw bills, staff, guests
  ('investor','view','reports','finance'), ('investor','view','reports','normal'),
  -- Franchisor: roll-up of franchisees, royalties, brand KPIs
  ('franchisor','view','reports.rollup','finance'), ('franchisor','view','reports.royalties','finance'),
  ('franchisor','view','reports.daily','finance'), ('franchisor','view','reports','normal'),
  -- Company MD: all operations, approves bills, no shareholder data, no payroll
  ('company_md','view','*','normal'), ('company_md','create','*','normal'),
  ('company_md','edit','*','normal'), ('company_md','approve','*','normal'), ('company_md','export','*','normal'),
  ('company_md','view','reports','finance'), ('company_md','view','bills','finance'),
  ('company_md','approve','bills','finance'), ('company_md','view','users','normal'),
  ('company_md','admin','users','normal'),
  -- Site manager: his site only (scope comes from the membership)
  ('site_manager','view','reports.site','normal'), ('site_manager','upload','bills','normal'),
  ('site_manager','view','tasks','normal'), ('site_manager','create','tasks','normal'),
  ('site_manager','edit','tasks','normal'), ('site_manager','view','orders','normal'),
  ('site_manager','edit','orders','normal'),
  -- Accountant: bills and bank of assigned companies, export to DATEV, no payroll, no shareholder
  ('accountant','view','bills','finance'), ('accountant','edit','bills','finance'),
  ('accountant','approve','bills','finance'), ('accountant','export','bills','finance'),
  ('accountant','view','bank','finance'), ('accountant','view','reports','finance'),
  -- Tax adviser office: bookkeeping module and reports of its clients, not brain, tasks or other modules
  ('tax_adviser_office','view','bills','finance'), ('tax_adviser_office','edit','bills','finance'),
  ('tax_adviser_office','approve','bills','finance'), ('tax_adviser_office','export','bills','finance'),
  ('tax_adviser_office','view','bank','finance'), ('tax_adviser_office','view','reports','finance'),
  -- Payroll: payroll and hours of assigned companies, nothing else
  ('payroll','view','payroll','personal'), ('payroll','edit','payroll','personal'),
  ('payroll','export','payroll','personal'), ('payroll','view','hours','personal'),
  -- Staff: own tasks, own payslips and hours (row filter "own" is enforced by the module)
  ('staff','view','tasks.own','normal'), ('staff','edit','tasks.own','normal'),
  ('staff','view','payslips.own','personal'), ('staff','view','hours.own','personal'),
  -- Auditor: read only, the membership carries an expiry date
  ('auditor','view','*','normal'), ('auditor','view','bills','finance'),
  ('auditor','view','bank','finance'), ('auditor','view','reports','finance')
)
insert into hub.role_rights (role_id, action, resource, label)
select r.id, v.action::hub.right_action, v.resource, v.label::hub.right_label
from v join hub.roles r on r.key = v.role_key and r.org_id is null;

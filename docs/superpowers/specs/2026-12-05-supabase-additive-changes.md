# Supabase (Cloud) — Changes Needed for the New Features

**Date:** 2026-12-05
**Status:** Design for review. No SQL run yet.
**Goal:** Cloud mode gets the same new features as Local mode (waiter allocation, covers billing, reports, categories, sections, item timings), **without breaking the current flow** or older app versions.

---

## 1. Rules for every change

1. **Add only.** No column is renamed, dropped or changed in type. No existing CHECK constraint is changed.
2. **Every new column is nullable or has a default**, so existing rows and older app versions keep working.
3. **Old fields keep being written** where an old screen still reads them (e.g. `item_master.section_label`, `table_master.section`).
4. **Security matches the live tables.** The app signs in with its own `user_profiles` table (anon key, no Supabase Auth JWT with a `company_id`). The newest live tables (inventory module) have **no RLS**, and every query filters by `company_id`. New tables follow the same pattern. A JWT-based policy would **block the app**, so tightening security (RPCs or Supabase Auth) is a separate, later project for all tables at once.
5. Tables the kitchen or tables screen watch live are added to the `supabase_realtime` publication.
6. Rollout: **(1)** add tables and columns → **(2)** backfill → **(3)** release the new app version. Steps 1–2 are invisible to the current app.

---

## 2. New tables

| Table | Columns (besides `id`, `company_id`, `created_at`, `updated_at`) | Why |
|---|---|---|
| `company_settings` | Numbering (`bill_number_mode`, `bill_prefix`, `bill_digits`, `bill_separator`, `bill_include_fy`, `takeaway_separate_series`, `takeaway_prefix`, `kot_number_mode`, `kot_prefix`, `kot_digits`, `kot_separator`, `kot_reset`); Waiter/ordering (`waiter_mode` default `'own_device'`, `ask_pax`, `discount_presets`, `allow_custom_discount`, `max_discount_percent`, `cancel_reasons`, `paid_table_visible_minutes`, `item_timings_enabled`); Tax/charges (`gst_type` default `'regular'`, `prices_include_gst`, `round_off`, `service_charge_percent`, `packing_charge`, `fssai_no`); Payments (`payment_modes`, `default_payment_mode`, `upi_id`); Kitchen/region/security (`kot_late_minutes`, `business_day_cutoff`, `timezone`, `report_paper`, `auto_lock_minutes`, `manager_approval`, `offline_login_days`) | All restaurant-wide settings (Step 3) |
| `number_series` | `series_key` (`bill` \| `bill_takeaway` \| `kot`), `device_code`, `period_key`, `next_value` | Atomic Bill & KOT counters starting at 1 (Step 3) |
| `printer` | `name`, `connection_type` (`lan` \| `usb` \| `bluetooth` \| `system`), `ip_address`, `port`, `usb_port`, `bluetooth_address`, `paper_width`, `cut_paper`, `open_cash_drawer`, `beep`, `print_local_images`, `sort_order`, `is_active` | Thermal & system printers (Step 8) |
| `printer_route` | `route_mode` (`one` \| `category`), `category_id`, `printer_id` | KOT routing by category (Step 8) |
| `item_category` | `name`, `color`, `sort_order`, `is_active` | Replaces typed `section_label` on items |
| `table_section` | `name`, `sort_order`, `is_active` | Replaces typed `section` on tables; floor map and reports |
| `menu_session` | `name`, `start_time`, `end_time`, `days_mask` int default 127, `color`, `sort_order`, `is_active` | Item timings (morning / afternoon / night) |
| `item_menu_session` | `item_id` → item_master, `menu_session_id` → menu_session; unique (item_id, menu_session_id) | Which items show in which session; none = all day |
| `bill_cover` | `bill_id` → bill_master, `cover_id` → table_cover, `cover_number`, `pax`, `cover_subtotal`; unique (bill_id, cover_id) | **One combined bill for several covers** |

---

## 3. New columns on existing tables

| Table | New columns | Notes |
|---|---|---|
| `item_master` | `category_id` uuid null → item_category | Keep writing `section_label` = category name for old screens |
| `table_master` | `section_id` uuid null → table_section; `allocated_waiter_id` uuid null → user_profiles; `sort_order` int default 0 | Keep writing `section` text |
| `table_session` | `waiter_id` uuid null; `waiter_name` text null | Waiter at the sitting |
| `kot_master` | `kind` text default `'order'` (`order`\|`cancel`); `cancel_reason` text null; `waiter_id` uuid null; `entered_by` uuid null; `seen_at` timestamptz null | Cancel slips; waiter; "seen by kitchen" |
| `bill_master` | `waiter_id` uuid null; `waiter_name` text null; `table_name` text null; `pax` int null; `cover_count` int null; `discount_value` numeric null; `net_sales` numeric null; `print_count` int default 0; `business_date` date null; `fy` text null; `settlement_no` text null | Reports, discount (₹ or %), print state, combined bill number |
| `bill_item` | `menu_session_id` uuid null; `out_of_time` bool default false | Item sold outside its timing (recorded, never blocked) |
| `user_profiles` | `is_waiter` bool default false; `color_slot` smallint null; `sort_order` int default 0 | Waiter lists and fixed colours |
| `company_print_config` | `show_fssai`, `show_upi_qr`, `show_waiter`, `show_pax`, `show_hsn`, `show_tax_breakup`, `unpaid_mark`, `kot_big_table`, `kot_show_waiter`, `kot_notes_bold`, `kot_use_kitchen_name`, `print_cancel_slip`, `mark_duplicate_reprint` | Bill & KOT layout flags (Step 8) |
| `user_permission` | `can_change_waiter`, `can_give_discount`, `can_cancel_items`, `can_reprint` bool default true | New actions |

**No change to existing CHECK constraints:**
- the existing `discount_type` values `percent` / `flat` are reused (`flat` = ₹ amount)
- "Print bill only" uses the existing `is_printed` / `printed_at`
- `payment_mode` keeps allowing `split` (the new UI just doesn't offer it)

---

## 4. Combined bill in Cloud mode (without changing the current flow)

Today Cloud keeps **one open bill per cover** (`bill_master.cover_id`), and items live in `bill_item` under that bill. That stays.

- **Bill one cover / separate bills:** unchanged. Each cover's bill is settled with its own number.
- **One combined bill:** each selected cover's bill is settled as today, and all of them are stamped with the same **`settlement_no`** (the number printed on the combined receipt). A `bill_cover` row links them.
- **Reports:**
  - **Bills** count distinct `COALESCE(settlement_no, bill_number)`, so a combined bill counts once.
  - **Sales, guests and covers** sum normally.

This keeps every existing query and screen working. Local mode uses the cleaner `bill` + `bill_cover` model instead.

---

## 5. Bill and KOT numbers

- **Configurable via `company_settings` + `number_series`:**
  - **Bill:** Common (default, e.g. `CAFE/2026-27/000124`) or Device-wise (`CAFE/P1/2026-27/000124`). Admin sets prefix, digits (`4`/`5`/`6`, default `6`), separator (`/` or `-`), whether to include financial year (1 April rollover, default on), and an optional separate Takeaway/Delivery series (`TA/...`). Always starts at `1`.
  - **KOT:** Common (default, e.g. `K-0042`) or Device-wise (`P1-K0042`). Admin sets prefix (`K`), digits (`3`/`4`/`5`, default `4`), separator (`-`, `/`, or none), and reset (`daily` / `fy` / `never`, default `daily`). Always starts at `1`.
  - **Before Step 3 SQL is run:** the app falls back seamlessly to the existing prefix/date pattern so nothing breaks.
- **Combined bill `settlement_no`:** the first covered bill's number, so no new counter is needed.
- `bill_master.fy` and `bill_master.business_date` (computed with `business_day_cutoff`) are populated on new bills.

---

## 6. Indexes (for the new reports)

| Index | Serves |
|---|---|
| `bill_master (company_id, business_date, status) INCLUDE (waiter_id, pax, net_sales, discount_amount)` | Waiter-wise sales and day-by-day trend (index-only) |
| `bill_master (company_id, business_date, status) INCLUDE (table_id, table_session_id, cover_count, pax, net_sales)` | Table-wise covers |
| `bill_master (company_id, waiter_id, business_date)` | Waiter drill-down |
| `kot_master (company_id, status, created_at)` | Kitchen screen |
| `table_master (company_id, allocated_waiter_id)` | Waiter chip filter |
| `item_menu_session (menu_session_id)` | Session menu |
| `category (company_id, is_active, sort_order)`, `section (…)`, `menu_session (…)` | Lists |

`table_id` on bills: if it isn't stored, the report reads it through `table_session_id`. Adding `bill_master.table_id` (nullable) is recommended for the index above.

---

## 7. Backfill (one-time, after the tables exist)

1. **Categories:** one `category` row per distinct `item_master.section_label` per company, then set `item_master.category_id`.
2. **Sections:** one `section` row per distinct `table_master.section`, then set `table_master.section_id`.
3. **company_settings:** one row per company with defaults (`waiter_mode = own_device`, so nothing changes for anyone).
4. **Bills:**
   - `business_date` = `bill_date` in IST, using the 04:00 cut-off
   - `fy` from `bill_number`
   - `net_sales` = `subtotal − discount_amount`
   - `pax` and `cover_count` from the cover/session
   - `waiter_name` left NULL for old bills; reports show them under "No waiter"
5. **Users:** `color_slot` assigned 1, 2, 3… by `created_at` for users marked `is_waiter`.

---

## 8. Realtime and security

- Add `kot_master`, `table_master`, `table_session`, `table_cover`, `bill_master` to `supabase_realtime` if they aren't already (kitchen chime, live tables).
- Security as in rule 4 (company_id filter in every query, no JWT RLS).
- **Kitchen chime per device** in Cloud mode is stored on the device (shared preferences). No table is needed.

---

## 9. What does NOT change in Supabase

- Table names, existing columns and existing constraints.
- Bill number format and the existing bill/KOT flow per cover.
- Company registration, super-admin approval, auth.
- Any screen in the current app version.

---

## 10. Open points

1. Add `bill_master.table_id` (nullable)? Recommended for fast table-wise reports.
2. Old bills have no waiter. Should they show as "No waiter" in reports (recommended), or be hidden?

---

## 11. SQL to run — step by step

Run each block in **Supabase → SQL Editor** before using that step's screens. Every block is **additions only** and **safe to re-run**. Old screens keep working: the old text columns (`section_label`, `section`) are still filled by the app.

### Step 2 — Categories & Sections

```sql
-- ─── 1. Item categories (replaces typed item_master.section_label) ───
create table if not exists item_category (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references company_master(id) on delete cascade,
  name        text not null,
  color       text,
  sort_order  integer not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists uq_item_category_name
  on item_category (company_id, lower(name));
create index if not exists idx_item_category_list
  on item_category (company_id, is_active, sort_order);

-- ─── 2. Table sections (replaces typed table_master.section) ───
create table if not exists table_section (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references company_master(id) on delete cascade,
  name        text not null,
  sort_order  integer not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists uq_table_section_name
  on table_section (company_id, lower(name));
create index if not exists idx_table_section_list
  on table_section (company_id, is_active, sort_order);

-- ─── 3. Links on existing tables (nullable → old app unaffected) ───
alter table item_master  add column if not exists category_id uuid
  references item_category(id) on delete set null;
alter table table_master add column if not exists section_id uuid
  references table_section(id) on delete set null;
create index if not exists idx_item_master_category on item_master (category_id);
create index if not exists idx_table_master_section on table_master (section_id);

-- ─── 4. Backfill from the old typed text (one row per distinct name) ───
insert into item_category (company_id, name, sort_order)
select company_id, min(trim(section_label)), row_number() over (partition by company_id order by lower(trim(section_label)))
from item_master
where section_label is not null and trim(section_label) <> ''
group by company_id, lower(trim(section_label))
on conflict do nothing;

update item_master im
set category_id = c.id
from item_category c
where im.category_id is null
  and c.company_id = im.company_id
  and lower(c.name) = lower(trim(im.section_label));

insert into table_section (company_id, name, sort_order)
select company_id, min(trim(section)), row_number() over (partition by company_id order by lower(trim(section)))
from table_master
where section is not null and trim(section) <> ''
group by company_id, lower(trim(section))
on conflict do nothing;

update table_master tm
set section_id = s.id
from table_section s
where tm.section_id is null
  and s.company_id = tm.company_id
  and lower(s.name) = lower(trim(tm.section));
```

**After running:** open the app → Admin → **Categories & Sections**. Your existing item sections and table sections appear as lists. Until this SQL is run, the app keeps the old typed fields and the new screen shows "Run the Step 2 SQL first".

### Step 3 — Settings & Bill/KOT Numbering

```sql
-- ─── 1. Company settings (one row per company) ─────────────────────────────
create table if not exists company_settings (
  id                         uuid primary key default gen_random_uuid(),
  company_id                 uuid not null unique references company_master(id) on delete cascade,
  -- Numbering
  bill_number_mode           text not null default 'common',
  bill_prefix                text,
  bill_digits                integer not null default 6,
  bill_separator             text not null default '/',
  bill_include_fy            boolean not null default true,
  takeaway_separate_series   boolean not null default false,
  takeaway_prefix            text not null default 'TA',
  kot_number_mode            text not null default 'common',
  kot_prefix                 text not null default 'K',
  kot_digits                 integer not null default 4,
  kot_separator              text not null default '-',
  kot_reset                  text not null default 'daily',
  -- Waiter & ordering
  waiter_mode                text not null default 'own_device',
  ask_pax                    boolean not null default true,
  discount_presets           jsonb not null default '[5, 10, 15]'::jsonb,
  allow_custom_discount      boolean not null default true,
  max_discount_percent       numeric not null default 15,
  cancel_reasons             jsonb not null default '["Customer cancelled", "Wrong item", "Not available", "Quality complaint"]'::jsonb,
  paid_table_visible_minutes integer not null default 3,
  item_timings_enabled       boolean not null default true,
  -- Tax & charges
  gst_type                   text not null default 'regular',
  prices_include_gst         boolean not null default false,
  round_off                  text not null default 'nearest_1',
  service_charge_percent     numeric not null default 0,
  packing_charge             numeric not null default 0,
  fssai_no                   text,
  -- Payments
  payment_modes              jsonb not null default '["cash", "upi", "card"]'::jsonb,
  default_payment_mode       text not null default 'cash',
  upi_id                     text,
  -- Kitchen, business day & region, security
  kot_late_minutes           integer not null default 15,
  business_day_cutoff        time not null default '04:00',
  timezone                   text not null default 'Asia/Kolkata',
  report_paper               text not null default 'A4',
  auto_lock_minutes          integer not null default 10,
  manager_approval           jsonb not null default '{"discount_over_max": true, "cancel_after_print": true, "reprint": true}'::jsonb,
  offline_login_days         integer not null default 7,
  created_at                 timestamptz not null default now(),
  updated_at                 timestamptz not null default now()
);

-- ─── 2. Atomic Bill / KOT number counters ──────────────────────────────────
create table if not exists number_series (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references company_master(id) on delete cascade,
  series_key  text not null,
  device_code text not null default '',
  period_key  text not null default 'all',
  next_value  integer not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (company_id, series_key, device_code, period_key)
);

-- ─── 3. Bill FY & business_date columns (nullable → old app unaffected) ────
alter table bill_master add column if not exists fy text;
alter table bill_master add column if not exists business_date date;
create index if not exists idx_bill_master_company_bdate
  on bill_master (company_id, business_date);

-- ─── 4. Atomic counter increment RPC ───────────────────────────────────────
create or replace function next_series_number(
  p_company_id  uuid,
  p_series_key  text,
  p_device_code text default '',
  p_period_key  text default 'all'
) returns integer
language plpgsql
as $$
declare
  v_assigned integer;
begin
  insert into number_series (company_id, series_key, device_code, period_key, next_value)
  values (p_company_id, p_series_key, coalesce(p_device_code, ''), coalesce(p_period_key, 'all'), 2)
  on conflict (company_id, series_key, device_code, period_key)
  do update set
    next_value = number_series.next_value + 1,
    updated_at = now()
  returning number_series.next_value - 1 into v_assigned;

  return v_assigned;
end;
$$;

-- ─── 5. Seed one settings row per existing company ─────────────────────────
insert into company_settings (company_id, bill_prefix, gst_type)
select
  id,
  nullif(trim(company_code), ''),
  case when coalesce(has_gst, false) then 'regular' else 'none' end
from company_master
on conflict (company_id) do nothing;
```

**After running:** open the app → Admin → **Settings** to configure Bill/KOT numbering, tax, charges, ordering, payments, kitchen late time, business-day cut-off, and security. New bills and KOTs immediately follow these rules; old bills and KOTs keep their numbers. Until this SQL is run, new bills and KOTs continue using the existing numbering logic and the Settings screen falls back to defaults.

### Step 4 — Waiters & Table Allocation

```sql
-- ─── 1. User waiter flags & colour slot ────────────────────────────────────
alter table user_profiles add column if not exists is_waiter boolean not null default false;
alter table user_profiles add column if not exists color_slot smallint;
alter table user_profiles add column if not exists sort_order integer not null default 0;
create index if not exists idx_user_profiles_waiters
  on user_profiles (company_id, is_waiter, user_active, sort_order);

-- ─── 2. New action permissions ─────────────────────────────────────────────
alter table user_permission add column if not exists can_change_waiter boolean not null default true;
alter table user_permission add column if not exists can_give_discount boolean not null default true;
alter table user_permission add column if not exists can_cancel_items boolean not null default true;
alter table user_permission add column if not exists can_reprint boolean not null default true;

-- ─── 3. Table allocated waiter & display order ─────────────────────────────
alter table table_master add column if not exists allocated_waiter_id uuid
  references user_profiles(id) on delete set null;
alter table table_master add column if not exists sort_order integer not null default 0;
create index if not exists idx_table_master_waiter
  on table_master (company_id, allocated_waiter_id);

-- ─── 4. Waiter & entered_by snapshots on orders/bills ──────────────────────
alter table table_session add column if not exists waiter_id uuid
  references user_profiles(id) on delete set null;
alter table table_session add column if not exists waiter_name text;

alter table kot_master add column if not exists waiter_id uuid
  references user_profiles(id) on delete set null;
alter table kot_master add column if not exists entered_by uuid
  references user_profiles(id) on delete set null;

alter table bill_master add column if not exists waiter_id uuid
  references user_profiles(id) on delete set null;
alter table bill_master add column if not exists waiter_name text;
create index if not exists idx_bill_master_company_waiter_bdate
  on bill_master (company_id, waiter_id, business_date);

-- ─── 5. Backfill existing waiter-role users + colour slots ─────────────────
update user_profiles
set is_waiter = true
where lower(coalesce(user_role, '')) = 'waiter'
  and is_waiter = false;

with ranked as (
  select
    id,
    ((row_number() over (partition by company_id order by created_at, id) - 1) % 8) + 1 as slot
  from user_profiles
  where is_waiter = true
    and color_slot is null
)
update user_profiles up
set color_slot = ranked.slot
from ranked
where up.id = ranked.id;
```

**After running:** existing users with the `waiter` role automatically get `is_waiter = true` and fixed colour slots (1–8). Any staff member can be marked `Is waiter` in **Admin → User Master**, tables can be pre-allocated in **Admin → Table Master** (or directly from **Tables & KOT** when `Waiter mode = One main system`), and changing a table's waiter moves any running order too.

### Step 5 — Counter flow, covers & billing

> **Run order matters: Step 3, then Step 4, then this block** (it uses `business_date` from Step 3 and `waiter_id` columns from Step 4).
> Stock fix (§6 below) only matters if you installed the inventory module (`supabase_inventory_module.sql`); it is harmless otherwise.
> Re-running is safe. **Not yet run or tested on a real Supabase project — try it on a test project first.**

```sql
-- ─── 1. Combined bill link across multiple covers ──────────────────────────
create table if not exists bill_cover (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references bill_master(id) on delete cascade,
  cover_id uuid not null references table_cover(id) on delete cascade,
  cover_number int not null,
  pax int not null default 1,
  cover_subtotal numeric(12,2) not null default 0,
  created_at timestamptz not null default now(),
  unique (bill_id, cover_id)
);
create index if not exists idx_bill_cover_bill  on bill_cover (bill_id);
create index if not exists idx_bill_cover_cover on bill_cover (cover_id);

-- ─── 2. Cancel KOTs & kitchen "seen" state ─────────────────────────────────
alter table kot_master
  add column if not exists kind text not null default 'order',
  add column if not exists cancel_reason text,
  add column if not exists seen_at timestamptz;

-- ─── 3. Pre-bill state, discount value, combined settlement, cover metrics ─
alter table bill_master
  add column if not exists table_id uuid references table_master(id),
  add column if not exists table_name text,
  add column if not exists pax int,
  add column if not exists cover_count int,
  add column if not exists discount_value numeric,
  add column if not exists net_sales numeric,
  add column if not exists round_off numeric not null default 0,
  add column if not exists print_count int not null default 0,
  add column if not exists settlement_no text,
  add column if not exists is_printed boolean not null default false,
  add column if not exists printed_at timestamptz;

create index if not exists idx_bill_master_company_bdate
  on bill_master (company_id, business_date);
create index if not exists idx_bill_master_settlement
  on bill_master (company_id, settlement_no)
  where settlement_no is not null;

-- ─── 4. Settle / pre-bill one or more covers as ONE transaction ────────────
-- Every cover's bill update, the combined-bill links, the cover status and
-- closing the table session succeed or fail together. A bill that is no
-- longer open (already settled on another device) aborts the whole call.
create or replace function apply_bill_settlement(
  p_session_id  uuid,
  p_updates     jsonb,
  p_bill_covers jsonb   default '[]'::jsonb,
  p_cover_ids   uuid[]  default '{}',
  p_print_only  boolean default false
) returns void
language plpgsql
as $$
declare
  e       jsonb;
  v_count integer;
begin
  for e in select * from jsonb_array_elements(p_updates) loop
    update bill_master b set
      status          = coalesce(e->>'status', b.status),
      bill_number     = coalesce(e->>'bill_number', b.bill_number),
      payment_mode    = coalesce(e->>'payment_mode', b.payment_mode),
      billed_by       = coalesce((e->>'billed_by')::uuid, b.billed_by),
      bill_date       = coalesce((e->>'bill_date')::timestamptz, b.bill_date),
      subtotal        = coalesce((e->>'subtotal')::numeric, b.subtotal),
      discount_type   = coalesce(e->>'discount_type', b.discount_type),
      discount_amount = coalesce((e->>'discount_amount')::numeric, b.discount_amount),
      discount_value  = coalesce((e->>'discount_value')::numeric, b.discount_value),
      net_sales       = coalesce((e->>'net_sales')::numeric, b.net_sales),
      taxable_amount  = coalesce((e->>'taxable_amount')::numeric, b.taxable_amount),
      cgst_amount     = coalesce((e->>'cgst_amount')::numeric, b.cgst_amount),
      sgst_amount     = coalesce((e->>'sgst_amount')::numeric, b.sgst_amount),
      round_off       = coalesce((e->>'round_off')::numeric, b.round_off),
      total_amount    = coalesce((e->>'total_amount')::numeric, b.total_amount),
      is_printed      = coalesce((e->>'is_printed')::boolean, b.is_printed),
      printed_at      = coalesce((e->>'printed_at')::timestamptz, b.printed_at),
      print_count     = coalesce(b.print_count, 0) + 1,
      table_id        = coalesce((e->>'table_id')::uuid, b.table_id),
      table_name      = coalesce(e->>'table_name', b.table_name),
      pax             = coalesce((e->>'pax')::int, b.pax),
      cover_count     = coalesce((e->>'cover_count')::int, b.cover_count),
      settlement_no   = coalesce(e->>'settlement_no', b.settlement_no),
      waiter_id       = coalesce((e->>'waiter_id')::uuid, b.waiter_id),
      waiter_name     = coalesce(e->>'waiter_name', b.waiter_name),
      fy              = coalesce(e->>'fy', b.fy),
      business_date   = coalesce((e->>'business_date')::date, b.business_date)
    where b.id = (e->>'id')::uuid
      and b.status = 'open';

    get diagnostics v_count = row_count;
    if v_count = 0 then
      raise exception 'Bill % is no longer open (already settled?)', e->>'id';
    end if;
  end loop;

  if jsonb_array_length(coalesce(p_bill_covers, '[]'::jsonb)) > 0 then
    insert into bill_cover (bill_id, cover_id, cover_number, pax, cover_subtotal)
    select (x->>'bill_id')::uuid,
           (x->>'cover_id')::uuid,
           (x->>'cover_number')::int,
           coalesce((x->>'pax')::int, 1),
           coalesce((x->>'cover_subtotal')::numeric, 0)
    from jsonb_array_elements(p_bill_covers) x
    on conflict (bill_id, cover_id) do update set
      cover_number   = excluded.cover_number,
      pax            = excluded.pax,
      cover_subtotal = excluded.cover_subtotal;
  end if;

  if not p_print_only then
    update table_cover set status = 'billed' where id = any(p_cover_ids);
    update table_session
       set status = 'billed', closed_at = now()
     where id = p_session_id
       and not exists (
         select 1 from table_cover c
          where c.table_session_id = p_session_id and c.status = 'active'
       );
  end if;
end;
$$;

alter table kot_item alter column bill_item_id drop not null;
alter table kot_item add column if not exists item_name_snapshot text;
alter table kot_item drop constraint if exists kot_item_bill_item_id_fkey;
alter table kot_item
  add constraint kot_item_bill_item_id_fkey
  foreign key (bill_item_id) references bill_item(id) on delete set null;

-- ─── 5. Edit already-sent items as ONE transaction ─────────────────────────
-- Updates/deletes the bill lines, writes the CANCEL and/or extra ORDER kitchen
-- slips, returns stock for cancelled quantities and rewrites the bill totals.
-- Locks the bill first; refuses if it is no longer open.
create or replace function apply_sent_item_edits(
  p_company_id uuid,
  p_bill_id    uuid,
  p_session_id uuid,
  p_cover_id   uuid,
  p_edited_by  uuid,
  p_waiter_id  uuid,
  p_lines      jsonb  default '[]'::jsonb,
  p_delete_ids uuid[] default '{}',
  p_cancel_kot jsonb  default null,
  p_add_kot    jsonb  default null,
  p_bill       jsonb  default '{}'::jsonb
) returns void
language plpgsql
as $$
declare
  v_status text;
  v_kot_id uuid;
  r        record;
begin
  select status into v_status
    from bill_master
   where id = p_bill_id and company_id = p_company_id
   for update;
  if v_status is null then
    raise exception 'Bill not found';
  end if;
  if v_status <> 'open' then
    raise exception 'This bill is already settled and cannot be edited';
  end if;

  -- Return stock for every cancelled quantity (only if the inventory module
  -- is installed). Done before the lines change, from the quantities on file.
  if to_regclass('public.stock_ledger') is not null
     and to_regclass('public.variant_recipe') is not null
     and to_regclass('public.raw_material') is not null then
    for r in
      select bi.variant_id,
             bi.qty as old_qty,
             coalesce(n.new_qty, 0) as new_qty
        from bill_item bi
        left join (
          select (x->>'id')::uuid as id, (x->>'qty')::numeric as new_qty
            from jsonb_array_elements(p_lines) x
        ) n on n.id = bi.id
       where bi.bill_id = p_bill_id
         and (bi.id = any(p_delete_ids) or n.id is not null)
    loop
      if r.variant_id is not null and r.old_qty > r.new_qty then
        insert into stock_ledger (
          company_id, raw_material_id, movement_type, qty, unit_cost, staff_id, note
        )
        select p_company_id, vr.raw_material_id, 'void_reversal',
               vr.qty_per_unit * (r.old_qty - r.new_qty),
               rm.cost_per_unit, p_edited_by, 'Counter edit: items cancelled'
          from variant_recipe vr
          join raw_material rm on rm.id = vr.raw_material_id
         where vr.item_variant_id = r.variant_id;
      end if;
    end loop;
  end if;

  -- Bill lines whose quantity changes but stays above zero.
  update bill_item bi set
    qty          = (x->>'qty')::numeric,
    gross_amount = (x->>'gross_amount')::numeric,
    cgst_amount  = (x->>'cgst_amount')::numeric,
    sgst_amount  = (x->>'sgst_amount')::numeric,
    net_amount   = (x->>'net_amount')::numeric
  from jsonb_array_elements(p_lines) x
  where bi.id = (x->>'id')::uuid and bi.bill_id = p_bill_id;

  -- CANCEL slip for the kitchen.
  if p_cancel_kot is not null and jsonb_typeof(p_cancel_kot) = 'object' then
    insert into kot_master (
      company_id, bill_id, table_session_id, cover_id, kot_number, status,
      kind, cancel_reason, created_by, waiter_id, entered_by
    ) values (
      p_company_id, p_bill_id, p_session_id, p_cover_id,
      p_cancel_kot->>'kot_number', 'pending',
      'cancel', p_cancel_kot->>'cancel_reason', p_edited_by, p_waiter_id, p_edited_by
    ) returning id into v_kot_id;

    insert into kot_item (kot_id, bill_item_id, item_name_snapshot, qty, notes, status)
    select v_kot_id,
           nullif(i->>'bill_item_id', '')::uuid,
           i->>'item_name_snapshot',
           (i->>'qty')::numeric,
           i->>'notes', 'pending'
      from jsonb_array_elements(coalesce(p_cancel_kot->'items', '[]'::jsonb)) i;
  end if;

  -- Extra ORDER slip when quantities were increased.
  if p_add_kot is not null and jsonb_typeof(p_add_kot) = 'object' then
    insert into kot_master (
      company_id, bill_id, table_session_id, cover_id, kot_number, status,
      kind, created_by, waiter_id, entered_by
    ) values (
      p_company_id, p_bill_id, p_session_id, p_cover_id,
      p_add_kot->>'kot_number', 'pending',
      'order', p_edited_by, p_waiter_id, p_edited_by
    ) returning id into v_kot_id;

    insert into kot_item (kot_id, bill_item_id, item_name_snapshot, qty, status)
    select v_kot_id,
           nullif(i->>'bill_item_id', '')::uuid,
           i->>'item_name_snapshot',
           (i->>'qty')::numeric, 'pending'
      from jsonb_array_elements(coalesce(p_add_kot->'items', '[]'::jsonb)) i;
  end if;

  -- Lines removed completely (their kitchen rows keep item_name_snapshot).
  delete from bill_item
   where bill_id = p_bill_id and id = any(p_delete_ids);

  -- New totals; reset any stale pre-bill discount / printed state.
  -- If every line on the bill was cancelled, cancel the empty bill & cover
  -- and close the sitting if no active covers remain.
  update bill_master set
    subtotal        = (p_bill->>'subtotal')::numeric,
    taxable_amount  = (p_bill->>'taxable_amount')::numeric,
    cgst_amount     = (p_bill->>'cgst_amount')::numeric,
    sgst_amount     = (p_bill->>'sgst_amount')::numeric,
    total_amount    = (p_bill->>'total_amount')::numeric,
    discount_amount = 0,
    discount_type   = null,
    discount_value  = null,
    net_sales       = null,
    round_off       = 0,
    is_printed      = false,
    status          = case when coalesce((p_bill->>'subtotal')::numeric, 0) <= 0
                           and jsonb_array_length(coalesce(p_lines, '[]'::jsonb)) = 0
                      then 'cancelled' else status end
  where id = p_bill_id;

  if coalesce((p_bill->>'subtotal')::numeric, 0) <= 0
     and jsonb_array_length(coalesce(p_lines, '[]'::jsonb)) = 0 then
    update table_cover set status = 'billed' where id = p_cover_id;
    update table_session
       set status = 'billed', closed_at = now()
     where id = p_session_id
       and not exists (
         select 1 from table_cover c
          where c.table_session_id = p_session_id and c.status = 'active'
       );
  end if;
end;
$$;

-- ─── 6. Stock fix (only if the inventory module is installed) ──────────────
-- A CANCEL slip must not deduct stock again. Stock for cancelled quantities
-- is returned inside apply_sent_item_edits above.
create or replace function deduct_stock_on_kot()
returns trigger
language plpgsql
security definer
as $$
declare
  v_variant_id uuid;
  v_company_id uuid;
  v_staff_id   uuid;
  v_kind       text;
begin
  select km.company_id, km.created_by, coalesce(km.kind, 'order')
    into v_company_id, v_staff_id, v_kind
    from kot_master km where km.id = NEW.kot_id;

  if v_kind = 'cancel' then
    return NEW;
  end if;

  select bi.variant_id into v_variant_id
    from bill_item bi where bi.id = NEW.bill_item_id;

  if v_variant_id is null or v_company_id is null then
    return NEW;
  end if;

  insert into stock_ledger (
    company_id, raw_material_id, movement_type, qty, unit_cost, kot_item_id, staff_id, note
  )
  select v_company_id, vr.raw_material_id, 'consumed',
         -(vr.qty_per_unit * coalesce(NEW.qty, 0)),
         rm.cost_per_unit, NEW.id, v_staff_id, 'auto KOT deduction'
    from variant_recipe vr
    join raw_material rm on rm.id = vr.raw_material_id
   where vr.item_variant_id = v_variant_id;

  return NEW;
end;
$$;
```

**After running:**
- Combined cover settlements stamp the same `settlement_no` and link the covers through `bill_cover`, all in one transaction.
- "Print bill only" saves `is_printed`, `printed_at` and `print_count`, so floor tiles turn yellow (**Bill printed**).
- Reducing or deleting already-sent items writes a CANCEL slip (`kind = 'cancel'`), returns stock and fixes the totals in one transaction; a dropped connection can no longer leave a half-edited bill.
- Counter billing and "Edit sent items" need these two functions: without this SQL they show **"Database update needed"** instead of saving partially. Other screens keep working, and a yellow banner reports any new details that could not be saved.

### Step 6 — Item timings (Morning / Afternoon / Night)

> Independent of Steps 3–5 (only needs the base tables). Safe to re-run. **Not yet run on a real project.**
> Nothing changes for a restaurant until it adds a timing: with no timings the POS shows every item and records nothing extra.

```sql
-- ─── 1. Timings ────────────────────────────────────────────────────────────
-- end_time earlier than start_time means the window crosses midnight
-- (e.g. 22:00 – 02:00). days_mask: bit 0 = Monday … bit 6 = Sunday (127 = every day).
create table if not exists menu_session (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references company_master(id) on delete cascade,
  name        text not null,
  start_time  time not null,
  end_time    time not null,
  days_mask   integer not null default 127,
  color       text,
  sort_order  integer not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (start_time <> end_time),
  check (days_mask between 1 and 127)
);
create unique index if not exists uq_menu_session_name
  on menu_session (company_id, lower(name));
create index if not exists idx_menu_session_list
  on menu_session (company_id, is_active, sort_order);

-- ─── 2. Which item groups belong to which timing ───────────────────────────
-- An item group with NO rows here is sold all day.
create table if not exists item_menu_session (
  item_id          uuid not null references item_master(id) on delete cascade,
  menu_session_id  uuid not null references menu_session(id) on delete cascade,
  company_id       uuid not null references company_master(id) on delete cascade,
  primary key (item_id, menu_session_id)
);
create index if not exists idx_item_menu_session_session
  on item_menu_session (menu_session_id);
create index if not exists idx_item_menu_session_company
  on item_menu_session (company_id);

-- ─── 3. Record on every sold line ──────────────────────────────────────────
alter table bill_item
  add column if not exists menu_session_id uuid references menu_session(id) on delete set null,
  add column if not exists out_of_time boolean not null default false;
create index if not exists idx_bill_item_out_of_time
  on bill_item (out_of_time) where out_of_time;
```

**After running:** open the app → Admin → **Menu Timings** to add timings, then tick them on each **Item Group**. The POS shows a timing chip; out-of-time items are hidden from the grid but still found by search and can be added (never blocked). Each sold line saves the timing that was running and whether it was out of time. Price is the same at all times.

### Step 7 — Kitchen updates (chime, cancel alerts, late tickets)

> The cancel-slip columns (`kind`, `cancel_reason`, `seen_at`) come from the **Step 5** SQL, so run Step 5 first. This step only adds an index. Safe to re-run. **Not yet run on a real project.**

```sql
-- Kitchen screen: open tickets of a restaurant, oldest first.
create index if not exists idx_kot_master_kitchen
  on kot_master (company_id, status, created_at);
```

**Per device, not in the database:** chime on/off, chime sound, cancel-alert sound and "repeat until seen" are saved on each device (Settings → Kitchen). **Per restaurant:** "Mark KOT late after" is `company_settings.kot_late_minutes` (Step 3).

### Step 8 — Printing (printers, KOT routing, bill & KOT layout)

> Independent of Steps 3–7. Safe to re-run. **Not yet run on a real project.**
> `company_print_config` already exists in the live database; this block only adds missing columns to it (and creates it if a database somehow lacks it).
> Note: routing rows are keyed by the **category name** (lower-case) rather than a category id, so routing works with or without the Step 2 categories.

```sql
-- ─── 1. Printers (shared by the whole restaurant) ──────────────────────────
-- address: LAN = IP, Bluetooth = MAC, USB = the printer's name on that PC.
create table if not exists printer (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references company_master(id) on delete cascade,
  name        text not null,
  connection  text not null default 'lan'
              check (connection in ('lan', 'usb', 'bluetooth', 'system')),
  address     text not null default '',
  port        integer not null default 9100,
  paper       text not null default '80',   -- '80' | '58' | 'A4' | 'A5'
  cut_paper   boolean not null default true,
  open_drawer boolean not null default false,
  beep        boolean not null default false,
  is_active   boolean not null default true,
  sort_order  integer not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists idx_printer_company
  on printer (company_id, is_active, sort_order);

-- ─── 2. Layout switches, copies, routing mode ──────────────────────────────
create table if not exists company_print_config (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references company_master(id) on delete cascade
);
create unique index if not exists uq_print_config_company
  on company_print_config (company_id);

alter table company_print_config
  add column if not exists print_gstin            boolean not null default true,
  add column if not exists print_hsn              boolean not null default false,
  add column if not exists print_qr_code          boolean not null default true,
  add column if not exists footer_text            text,
  add column if not exists copies_bill            integer not null default 1,
  add column if not exists copies_kot             integer not null default 1,
  add column if not exists auto_print_kot         boolean not null default true,
  add column if not exists auto_print_bill        boolean not null default false,
  add column if not exists show_fssai             boolean not null default true,
  add column if not exists show_table             boolean not null default true,
  add column if not exists show_waiter            boolean not null default true,
  add column if not exists show_pax               boolean not null default true,
  add column if not exists show_tax_breakup       boolean not null default true,
  add column if not exists kot_big_table          boolean not null default true,
  add column if not exists kot_show_waiter        boolean not null default true,
  add column if not exists kot_notes_bold         boolean not null default true,
  add column if not exists kot_use_kitchen_name   boolean not null default true,
  add column if not exists print_cancel_slip      boolean not null default true,
  add column if not exists mark_duplicate_reprint boolean not null default true,
  add column if not exists kot_route_mode         text not null default 'one',
  add column if not exists default_kot_printer_id uuid references printer(id) on delete set null,
  add column if not exists updated_at             timestamptz not null default now();

-- ─── 3. KOT routing by category ────────────────────────────────────────────
-- A category with no row here prints on the default KOT printer.
create table if not exists printer_route (
  company_id    uuid not null references company_master(id) on delete cascade,
  category_key  text not null,                          -- lower-case category name
  printer_id    uuid not null references printer(id) on delete cascade,
  primary key (company_id, category_key)
);
create index if not exists idx_printer_route_printer
  on printer_route (printer_id);
```

**After running:** open the app → Admin → **Printing** to add printers, choose where KOTs print, and set the bill and KOT layout. Until this SQL is run the Printing screen shows "Database update needed" and nothing is printed automatically.

**Per device (not in the database):** which printer *this* device prints bills on.

### Step 9 — Reports (Waiter-wise sales, Table-wise covers)

The reports need the Step 3, 4 and 5 SQL (waiter, table, pax and cover columns on
`bill_master`). This block only adds the index for the date filter they use.

```sql
create index if not exists idx_bill_master_company_bill_date
  on bill_master (company_id, bill_date);
```

### Roles & user access

Two new tables; nothing existing changes. Until this is run, everyone gets the
built-in access of their role and role changes cannot be saved. Like the other
new tables it follows the live pattern (no JWT RLS), so these checks are made by
the app, not by the database.

```sql
create table if not exists access_role (
  company_id  uuid not null references company_master(id) on delete cascade,
  role_key    text not null,
  role_name   text not null,
  note        text,
  base_role   text not null,
  permissions jsonb not null default '{}'::jsonb,
  updated_at  timestamptz not null default now(),
  primary key (company_id, role_key)
);

create table if not exists user_access (
  user_id    uuid primary key references user_profiles(id) on delete cascade,
  role_key   text,
  overrides  jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
```

### Later steps
Each later step (timings, kitchen, printing/routing/layout, reports) adds its own block here, from the tables in §2–§3, when that step is built.

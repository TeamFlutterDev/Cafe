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
| `company_settings` | `waiter_mode` text default `'own_device'` (`own_device`\|`main_system`); `discount_presets` jsonb default `[5,10,15]`; `allow_custom_discount` bool default true; `max_discount_percent` numeric null; `business_day_cutoff` time default `'04:00'`; `cancel_reasons` jsonb (4 defaults); `report_paper` text default `'A4'` | Waiter mode, discounts, cancel reasons, day cut-off, print size |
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

- **Bill:** unchanged. The current `<company_code>/<FY>/<seq>` format (e.g. `CAFE/2026-27/000124`) is already financial-year based. The new `fy` column is filled with the same FY.
- **Combined bill `settlement_no`:** the first covered bill's number, so no new counter is needed.
- **KOT:** unchanged.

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

### Later steps
Each later step (settings, waiters, covers/billing, timings, kitchen, reports) adds its own block here, from the tables in §2–§3, when that step is built.

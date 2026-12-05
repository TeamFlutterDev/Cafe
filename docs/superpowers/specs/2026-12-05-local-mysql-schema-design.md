# Local MySQL Schema — Architecture Design

**Date:** 2026-12-05
**Status:** Design for review. No DDL/code yet.
**Builds on:** `2026-12-05-local-mysql-offline-sync-design.md` (requirements) and the three locked UI previews.
**Replaces for local mode:** `docs/backend-migration/schema.mysql.sql` (a 1:1 port of Supabase, kept as reference only).

---

## 1. Why a redesign (not the existing schema)

The existing MySQL file copies the Supabase tables 1:1. That was fine for a server port, but it doesn't fit offline sync or the new screens:

| # | Problem in existing schema | Effect | Fix in this design |
|---|---|---|---|
| 1 | `item_master` is really the *item group*, and `item_variant` is the *selling item*. Price lives in 4 places (`item_master.base_rate`, `item_variant.base_rate` "0 = inherit", `rate_override` legacy, `inclusive_rate`). | Confusing code; wrong price risk | `category` → `item` → `item_variant`. **Price only on the variant.** Every item has ≥1 variant ("Regular"). |
| 2 | ~20 boolean flags duplicated on group *and* variant (online/pos/qr/self-order/dine-in/takeaway/delivery visible…); `current_stock` on variant conflicts with raw-material inventory | Wide rows, unclear rules | Two small `SET` columns for channels/order types on the item only; stock only via raw materials + recipes |
| 3 | No category table: categories are free text (`section_label`) | Typos split categories; no ordering | `category` table |
| 4 | **One bill per cover, created when ordering** (`bill_master` = running order; `kot_master.bill_id NOT NULL`) | Can't do "**one combined bill for several covers**", "Print bill only" or cancel slips cleanly | Separate **order lines** (what was ordered) from **bills** (settlement). A bill links to 1..n covers via `bill_cover`. |
| 5 | Numbers from server counters (`bill_counter`, `kot_counter`, `MAX+1` style) | Impossible offline | Device-prefixed numbers (`P1-000124`), unique in MySQL |
| 6 | Many tables have no `updated_at` (tables, sessions, covers, KOT items, inventory); there's no `device_id` or soft delete | Delta sync impossible; deletes never reach devices | Standard sync columns on every synced table (§3) |
| 7 | Missing new fields: waiter allocation, waiter on bill, pax/covers on bill, discount type, print state, cancel KOT, sections, business date | New UI can't be stored | Added (§5) |

**Supabase stays as it is.** Supabase only gets *additive* columns for the new features (§9), so its current flow is unchanged. Local mode uses this cleaner schema; `LocalMySqlBackend` maps rows to the same shapes the screens already use.

---

## 2. Design principles

1. **IDs: UUIDv7 as `CHAR(36) CHARACTER SET ascii COLLATE ascii_bin`**, generated on the device. UUIDv7 is time-ordered, so inserts append to the end of the index (fast, no page splits), and offline devices never collide.
2. **Server time drives sync.** `updated_at` is set **by MySQL** (`DEFAULT/ON UPDATE CURRENT_TIMESTAMP(3)`), never by the device, so wrong phone clocks can't break sync.
3. **Snapshots on transactions.** Bills, KOTs and order lines store names, prices, tax rates and waiter name *at that moment*. Reports and reprints never depend on today's master data.
4. **Add-only money and stock history.** Bills are cancelled, never deleted. Stock is a ledger plus a running balance.
5. **Indexes match the real queries** (§7). Every hot screen query is one index range scan.
6. **Business date.** Every transaction stores `business_date` (DATE), computed with the restaurant's day cut-off (e.g. 04:00). Night-shift bills after midnight count for the right day, and reports filter on a plain DATE index.
7. **InnoDB, utf8mb4, MySQL 8.0+**, money `DECIMAL(12,2)`, qty `DECIMAL(12,3)`, times `DATETIME(3)` UTC.

---

## 3. Standard columns

**Every synced table** has:

| Column | Type | Purpose |
|---|---|---|
| `id` | CHAR(36) ascii_bin, PK | UUIDv7 from device |
| `company_id` | CHAR(36) | Kept even with one restaurant: same shape as cloud; leading index column |
| `created_at` | DATETIME(3) DEFAULT now | |
| `updated_at` | DATETIME(3) DEFAULT now ON UPDATE now | **Pull cursor** |
| `device_id` | CHAR(36) NULL | Which device created / last changed it |

**Master tables also** have `is_active` (hide) and `deleted_at` (removed; devices drop it on pull).

**Transaction tables also** have `row_version INT` (optimistic lock): `UPDATE … WHERE id=? AND row_version=?`. If two phones edit the same cover, the second edit is rejected, re-pulled and retried, so nothing is silently overwritten.

**Local-only columns (sqflite, not in MySQL):** `sync_status` (pending / synced / failed), `sync_attempts`, `sync_error`.

---

## 4. Entity map

```
                    company ── company_settings, print_config, tax_group, device
                       │
     ┌─────────────────┼──────────────────────────────┬───────────────────┐
   users            category                      section              raw_material
     │ permission      │                               │                   │
     │                item ── media (image)        dining_table ──(allocated_waiter_id → users)
     │                 │                               │                   │
     │            item_variant ── recipe ─────────────────────────────────┘
     │                 │                               │
     │                 │                        table_session  (one sitting; waiter, pax)
     │                 │                               │
     │                 │                             cover  (group at the table)
     │                 │                               │
     │                 └──────────────────────► order_line  (what was ordered, per cover)
     │                                                 │
     │                    kot ── kot_line ◄────────────┤  (order / CANCEL slips to kitchen)
     │                                                 │
     │                    bill ── bill_cover ──► cover │
     │                      └──── bill_line ◄──────────┘  (GST snapshot per line)
     │
     └── stock_ledger ──► stock_balance        audit_log
```

---

## 5. Tables

Standard columns (§3) are not repeated below. **Bold** = new compared with the existing schema.

### 5.1 Company & setup

**`company`**: name, code, address, city, state, phone, email, gstin, pan, currency, timezone, logo_media_id, has_gst, has_table_management.

**`company_settings`** (1 row per company)
| Column | Notes |
|---|---|
| **`waiter_mode`** | `own_device` (default) \| `main_system` |
| **`business_day_cutoff`** | TIME, default `04:00` |
| **`discount_presets`** | JSON, default `[5,10,15]` |
| **`allow_custom_discount`** | bool |
| **`max_discount_percent`** | guardrail, nullable |
| **`round_off`** | `none` \| `nearest_1` |
| **`cancel_reasons`** | JSON, default the 4 reasons |
| **`offline_login_days`** | default 7 |
| **`schema_version`** | int: app refuses to sync on mismatch |

**`print_config`**: existing fields (printer type, paper, logo, GSTIN, header, footer, copies, auto-print KOT/bill) plus **`report_paper`** (`A4`/`A5`).

**`tax_group`** (was `company_hsn`): hsn_code, description, gst_rate, cgst_rate, sgst_rate, igst_rate. UNIQUE (company_id, hsn_code).

**`device`** (**new**)
| Column | Notes |
|---|---|
| name, platform (`android`/`ios`/`windows`) | |
| `bill_prefix` | e.g. `P1`, `D1`; UNIQUE (company_id, bill_prefix) |
| `kot_prefix` | defaults to bill prefix |
| app_version, last_seen_at, last_push_at, last_pull_at | shown on an admin "devices" screen |
| `settings` JSON | **per-device**: kitchen chime on/off, chime sound, cancel-alert sound, printer, KDS mode |

> **Kitchen chime:** today `_chimeOn` resets on every app restart. It moves into `device.settings` so each kitchen screen remembers its own chime choice and sound. A cancel slip can use a different alert sound.

### 5.2 Users

**`app_user`** (was `user_profiles`)
| Column | Notes |
|---|---|
| employee_code, display_name, username, password_hash (bcrypt/argon2), role, mobile, email, avatar_media_id, is_active | |
| **`is_waiter`** | shows in waiter pickers and reports |
| **`color_slot`** | TINYINT 1–8, assigned once at creation in fixed order. The same waiter keeps the same colour on every screen. |
| **`sort_order`** | order in waiter lists / chips |
| `token_version` | bump = force logout on all devices at next sync |

UNIQUE (company_id, username), UNIQUE (company_id, employee_code), KEY (company_id, is_waiter, is_active, sort_order).

**`user_permission`**: one row per user (existing permission flags) plus **`can_change_waiter`**, **`can_give_discount`**, **`can_cancel_items`**, **`can_reprint`**.

### 5.3 Menu (redesigned)

**`category`** (**new**): name, local_name, color, sort_order, is_active. KEY (company_id, is_active, sort_order).

**`item`** (the product; was "item group")
| Column | Notes |
|---|---|
| `category_id` | FK |
| code, name, short_name, local_name, description | UNIQUE (company_id, code) |
| `food_type` | `veg` \| `non_veg` \| `egg` |
| `tax_group_id` | default tax for its variants |
| `image_media_id` | → `media` |
| `channels` | SET('pos','online','qr','self_order'), replaces 4 booleans |
| `order_types` | SET('dine_in','takeaway','delivery'), replaces 3 booleans |
| `badge`, `is_featured` | merchandising, kept small |
| `search_text` | VARCHAR(500): name + short + local + keywords, lower-case; used for fast search on the device |
| `sort_order`, `is_active` | |
| `default_variant_id` | no FK (avoids the circular FK); app keeps it valid |

**`item_variant`** (what is actually sold; always ≥1 per item)
| Column | Notes |
|---|---|
| `item_id` | FK |
| `name` | "Regular" when the item has no real variants |
| **`price`** | **the only price** |
| `price_includes_tax` | bool |
| `tax_group_id` | NULL = use item's |
| kitchen_name, print_name | |
| sku, barcode | KEY (company_id, barcode) |
| `is_available` | quick "sold out" toggle from the POS |
| `is_default`, sort_order, is_active, prep_minutes | |

UNIQUE (item_id, name). One default per item via a generated column (as before).

Dropped from the menu tables: duplicated visibility booleans, `current_stock`, `rate_override`, `inclusive_rate`, `base_rate` inheritance, `sync_version`.

**`media`** (**new**; images, local mode)
| Column | Notes |
|---|---|
| owner_type (`item`/`user`/`company`), owner_id | |
| `hash` | SHA-256 of bytes: devices download only when it changes |
| mime, width, height, bytes_len | |
| `data` | MEDIUMBLOB (WebP ~15–30 KB) |

KEY (company_id, updated_at). Item rows point to `media.id`, so **menu pulls never carry image bytes**.

### 5.3a Item timings: menu sessions (**new**, proposed)

Some items are sold only at certain times (breakfast in the morning, meals in the afternoon, dinner at night). Others are sold all day.

**`menu_session`**
| Column | Notes |
|---|---|
| name | e.g. Morning, Afternoon, Night |
| start_time, end_time | TIME. `end < start` means it crosses midnight (e.g. 22:00–02:00) |
| days_mask | 7 bits, Mon–Sun; default every day |
| color, sort_order, is_active | |

**`item_menu_session`** (which items belong to which session)
| Column | Notes |
|---|---|
| item_id, menu_session_id | PK (item_id, menu_session_id) |

**Rules**
- **Item with no session rows = all day.** This is the default, so existing items keep showing.
- An item can be in several sessions (e.g. Coffee in Morning **and** Night).
- The device decides what to show from **its own clock** (restaurant timezone), so it works offline.
- In the item master, the admin ticks Morning / Afternoon / Night, or leaves it as **All day**. A whole category can be ticked in one go (the app writes rows for each item).
- KEY (company_id, updated_at) on both tables for pull sync; KEY (menu_session_id) on the link table.

**Decided behaviour**
- **Price is the same at all times.** No price per session.
- **POS grid hides** items outside the current session (current-session + all-day items only).
- **Never blocked:** search shows every item. Out-of-time items appear greyed with a 🕐 label, and a tap still adds them. The session chip lets the counter switch menus. No permission needed.
- **Recorded:** each `order_line` (and its `bill_line` snapshot) stores `menu_session_id` (the session active when ordered, NULL if none) and `out_of_time` (bool: the item has sessions and none of them was active). Index `bill_line (company_id, out_of_time)` for a later "sold outside timing" report.

### 5.4 Floor

**`section`** (**new**): name, sort_order, is_active. Replaces free-text section, used by the floor map and reports.

**`dining_table`**
| Column | Notes |
|---|---|
| `section_id` | |
| table_no, display_name, seats, sort_order, is_active | UNIQUE (company_id, table_no) |
| **`allocated_waiter_id`** | NULL = No waiter. Fixed until changed. |
| **`live_status`** | `free` \| `busy` \| `bill_printed`, updated in the same transaction as the order or bill |
| **`current_session_id`** | NULL when free |
| **`live_total`**, **`live_covers`**, **`occupied_since`** | so the Tables screen is **one row per table, no joins** |

Polling the Tables screen = `WHERE company_id=? AND updated_at > ?`, which returns only tables that changed.

### 5.5 Ordering (redesigned)

**`table_session`** (one sitting at a table)
| Column | Notes |
|---|---|
| table_id, **`table_name`** (snapshot) | |
| **`waiter_id`, `waiter_name`** | from the allocation (main-system mode) or the logged-in waiter |
| opened_by, opened_at, closed_at | |
| status | `open` \| `closed` |
| **`pax_total`**, **`business_date`** | |

One open session per table: generated column `open_table_key = IF(status='open', table_id, NULL)` + UNIQUE.

**`cover`**
| Column | Notes |
|---|---|
| session_id, cover_no, label, **pax** | UNIQUE (session_id, cover_no) |
| status | `open` \| `bill_printed` \| `paid` \| `cancelled` |
| **`bill_id`** | set when billed |
| `row_version` | |

**`order_line`** (**new**: the running order; replaces "open bill + bill_item")
| Column | Notes |
|---|---|
| session_id, cover_id | |
| variant_id, item_id | for reporting |
| name_snapshot, kitchen_name_snapshot, unit_price, tax_rate_snapshot, price_includes_tax | |
| `qty` | **current** quantity (after edits) |
| notes | "less spicy" |
| **`menu_session_id`**, **`out_of_time`** | session active when ordered; true if sold outside the item's timing (§5.3a) |
| status | `active` \| `cancelled` (qty reduced to 0) |
| `row_version` | |

Editing a sent item updates `qty` here **and** writes a cancel KOT line (history lives in KOTs).

**`kot`**
| Column | Notes |
|---|---|
| kot_no | device-prefixed, e.g. `P1-K0458`; UNIQUE (company_id, kot_no) |
| session_id, cover_id, table_id, **table_name** | |
| **`kind`** | `order` \| `cancel` |
| **`cancel_reason`** | required when kind = cancel |
| **`waiter_id`, `entered_by`** | |
| status | `new` \| `preparing` \| `ready` \| `served` \| `void` |
| **`seen_at`** | set when the kitchen opens it; allows "repeat chime until seen" later |
| printed_at, business_date | |

**`kot_line`**: kot_id, order_line_id, name_snapshot, qty (positive; meaning comes from `kot.kind`), notes, status.

### 5.6 Billing (redesigned)

**`bill`**
| Column | Notes |
|---|---|
| bill_no | device-prefixed `P1-000124`; UNIQUE (company_id, bill_no) |
| session_id, table_id, **table_name**, section_id | snapshots for reports |
| **waiter_id, waiter_name** | from the session at billing time |
| billed_by, device_id | |
| bill_type | `dine_in` \| `takeaway` \| `delivery` |
| **pax**, **cover_count** | |
| subtotal | |
| **discount_type** | `none` \| `percent` \| `amount` |
| **discount_value** | 10 (%) or 100 (₹) |
| discount_amount | rupees actually taken off |
| **net_sales** | subtotal − discount (**before GST**, used by reports) |
| cgst, sgst, igst, round_off, total | |
| payment_mode | `cash` \| `upi` \| `card` (no split) |
| amount_received, change_returned | cash only |
| status | `printed` (Print bill only) \| `paid` \| `cancelled` |
| **print_count**, printed_at, paid_at | |
| cancelled_at, cancel_reason, cancelled_by | |
| **business_date** | |
| row_version | |

**`bill_cover`** (**new**; which covers this bill settles)
| Column | Notes |
|---|---|
| bill_id, cover_id, cover_no, pax, cover_subtotal | PK (bill_id, cover_id) |
| `active_cover_key` | generated `IF(is_active, cover_id, NULL)` + UNIQUE, so a cover can't be in two live bills |

- **One combined bill** = 1 bill + n `bill_cover` rows.
- **Separate bill per cover** = n bills × 1 row each.

**`bill_line`** (GST-proof snapshot, written when printed or settled): bill_id, cover_id, order_line_id, name, qty, rate, gross, discount_share, taxable, tax_rate, cgst, sgst, igst, net, **menu_session_id**, **out_of_time**.

### 5.7 Inventory

| Table | Purpose |
|---|---|
| **`raw_material`** | name, unit, reorder_level, cost_per_unit, is_active |
| **`recipe`** | variant_id, raw_material_id, qty_per_unit; UNIQUE (variant_id, raw_material_id) |
| **`stock_ledger`** | add-only: raw_material_id, **movement_type** (`sale`,`cancel_return`,`purchase`,`adjustment`,`staff`,`wastage`,`day_end`), qty (±), unit_cost, **source_type + source_id** (kot_line / manual), staff_id, shift_label, note, business_date. UNIQUE (source_type, source_id, raw_material_id), so a resent sync never double-deducts. |
| **`stock_balance`** | PK (company_id, raw_material_id): qty, updated_at. Updated **in the same transaction** as the ledger row, so current stock is one row read. |

### 5.8 Audit

**`audit_log`**: who did what on money or kitchen actions (discount, cancel items, change waiter, cancel bill, reprint). Columns: actor_id, device_id, action, entity, entity_id, before JSON, after JSON, created_at. KEY (company_id, created_at), KEY (entity, entity_id).

### 5.9 Cloud-only tables (not created in local MySQL)

`company_registration`, `super_admin_devices`, `auth_session`, `idempotency_key`, `bill_counter`, `kot_counter`.

---

## 6. Number generation (offline-safe)

**Decided: financial-year based**, in the same style the Supabase app already uses (`<company_code>/2026-27/<seq>`).

| Number | Format | Example | Resets |
|---|---|---|---|
| Bill | `<device_prefix>/<FY>/<6-digit seq>` | `P1/2026-27/000124` | every 1 April, per device |
| KOT | `<device_prefix>-K<4-digit seq>` | `P1-K0458` | every business day, per device (short for the kitchen) |

- The FY is computed from the bill's `business_date`: April–March, so `2026-27` runs from 1 Apr 2026 to 31 Mar 2027.
- Each device keeps its counters in sqflite: `bill_seq(fy)`, `kot_seq(business_date)`.
- MySQL enforces `UNIQUE (company_id, bill_no)` and `UNIQUE (company_id, business_date, kot_no)`. A duplicate can only mean a misconfigured device, and it's reported on the sync screen.
- `bill` also stores **`fy`** (e.g. `2026-27`) for GST-period reports.

---

## 7. Hot queries → indexes

| Screen / job | Query shape | Index |
|---|---|---|
| Login | user by username | UNIQUE (company_id, username) |
| Menu load (device) | active categories / items / variants | (company_id, is_active, sort_order) on each |
| **Pull sync** (every master table) | `updated_at > :cursor` | **(company_id, updated_at)** on every synced table |
| **Tables screen** | changed tables since last poll | (company_id, updated_at) on `dining_table` (denormalised live fields) |
| Table panel | covers + lines of one session | cover (session_id, cover_no); order_line (session_id, cover_id) |
| **Kitchen display** | open KOTs, oldest first | kot (company_id, status, created_at) |
| Kitchen poll / chime | new KOTs since cursor | kot (company_id, updated_at) |
| One open session per table | uniqueness | UNIQUE (open_table_key) |
| **Waiter-wise sales** | `GROUP BY waiter_id` for a date range, paid only | **covering** bill (company_id, business_date, status, waiter_id, pax, net_sales, discount_amount) |
| **Table-wise covers** | `GROUP BY table_id` | **covering** bill (company_id, business_date, status, table_id, session_id, cover_count, pax, net_sales) |
| **Day-by-day trend** | `GROUP BY business_date, waiter_id` | same covering index as waiter report |
| Report drill-down | bills of one waiter / table | bill (company_id, waiter_id, business_date), bill (company_id, table_id, business_date) |
| Bills history | by date, newest first | bill (company_id, business_date, created_at) |
| Current stock | one material | stock_balance PK |
| Stock ledger screen | by material + date | stock_ledger (company_id, raw_material_id, business_date) |
| Device image refresh | changed images | media (company_id, updated_at) |

"Covering" means MySQL answers the report **from the index alone**, without reading table rows. At one restaurant (~300 bills/day ≈ 110k/year) report queries stay in the low milliseconds for years. If a client ever reaches millions of bills, add a `daily_waiter_summary` roll-up table. Not needed now.

**Pull cursor rule:** each device stores, per table, the max `updated_at` it has seen, and re-reads from `cursor − 2 seconds`. This catches rows committed by a slower transaction at the same moment; duplicate rows are harmless (upsert by id).

---

## 8. Sync direction per table

| Pull only (server → device) | Push (device → server) | Both |
|---|---|---|
| company, company_settings, print_config, tax_group, app_user, user_permission, category, item, item_variant, menu_session, item_menu_session, media, section, raw_material, recipe, stock_balance | kot, kot_line, bill_line, stock_ledger, audit_log | **dining_table** (allocation from admin; live status from orders), **table_session**, **cover**, **order_line**, **bill**, **bill_cover**, device |

The "Both" tables use `row_version` for safe edits from more than one device.

**Push order inside one transaction:** session → cover → order_line → kot → kot_line → bill → bill_cover → bill_line → stock_ledger (+ stock_balance) → dining_table live fields → audit_log.

---

## 9. Supabase: additive changes only (current flow unchanged)

| Existing table | Add |
|---|---|
| `company_master` or a new `company_settings` | waiter_mode, discount_presets, allow_custom_discount, business_day_cutoff |
| `table_master` | allocated_waiter_id, section_id (+ new `section` table) |
| `table_session` | waiter_id, waiter_name |
| `kot_master` | kind, cancel_reason, waiter_id, seen_at |
| `bill_master` | waiter_id, waiter_name, table_name, pax, cover_count, discount_value, net_sales, print_count, business_date |
| `user_profiles` | is_waiter, color_slot, sort_order |
| new `bill_cover` | for the combined bill |

**Open point:** Supabase today keeps one open bill per cover. The cleanest way to support the combined bill there *without* changing the current flow is a new `bill_cover` link plus a "settlement bill" that groups the covers' bills under one printed number. That's decided in the build plan.

---

## 10. sqflite (device) mirror

- The same tables and columns as MySQL (TEXT for ids/dates, REAL→ stored as INTEGER paise for money to avoid float error), **plus** `sync_status`, `sync_attempts`, `sync_error`.
- Local-only: `sync_cursor(table_name, last_updated_at)`, `outbox` view = rows with `sync_status='pending'` ordered by push order, `device_counter(name, value)`.
- Indexes: `(sync_status)` on every pushed table; menu `(category_id, sort_order)`; `item.search_text`; order_line `(cover_id)`; bill `(business_date)`.
- Housekeeping: synced transactions older than 7 days are deleted; pending/failed never.

---

## 11. Decisions for review

1. **Redesign the local schema** (this document) and keep Supabase additive-only. ✅ recommended
2. **Every item has at least one variant**, and price lives only on the variant.
3. **Bill ≠ order:** `order_line` for the running order, `bill` + `bill_cover` for settlement.
4. **Denormalised live fields** on `dining_table` for a fast Tables screen.
5. **`business_date`** on transactions with a cut-off time (default 04:00).
6. **Money in sqflite stored as integer paise**, `DECIMAL(12,2)` in MySQL.
7. **Kitchen chime and sound saved per device** (`device.settings`).
8. **Bill number format:** ✅ decided: financial-year based, `P1/2026-27/000124` (§6).
9. **Item timings (menu sessions):** ✅ decided (§5.3a): hidden on grid, never blocked, out-of-time sales recorded, same price all day.
10. **Supabase changes:** listed separately in `2026-12-05-supabase-additive-changes.md`.

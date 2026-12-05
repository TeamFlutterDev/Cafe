# Local MySQL + Offline Sync, Waiter Allocation, Covers Billing & Reports — Requirements

**Date:** 2026-12-05
**Status:** Requirements agreed with product owner. UI previews for parts 2–4 are **locked**. No code written yet.

---

## 0. Why

Some restaurant clients want the POS to run **on their own computer, on their own network**, without the cloud. The data lives in **MySQL on the client's PC**. Waiters use phones, and the counter uses a Windows desktop app. Everything must keep working when Wi-Fi drops, and sync when it comes back.

Alongside this, every client (cloud **and** local) gets:
- **waiter ↔ table allocation** for restaurants that take all orders on one main counter system
- a faster **cover-wise order and billing flow**
- **waiter-wise sales** and **table-wise covers** reports

### Goals
- One app that runs either **Cloud (Supabase, today)** or **Local server (client's MySQL)**.
- Phones and PCs keep taking orders and printing bills **offline for up to a whole day**, with no data loss.
- The current Supabase flow keeps behaving **exactly as today**.

### Non-goals
- No backend/API server (decided: the app talks to MySQL directly).
- No multi-branch setup. **One MySQL per restaurant.**
- No migration of existing Supabase customers' data into local MySQL.
- No other software writes to the MySQL database. **Only our app writes to it.**
- No split payment on a bill.
- No access from outside the restaurant network.

### Anti-goals (failure even if it "works")
- Any change that alters the current Supabase flow for existing customers.
- Lost or duplicated bills after an offline period.
- MySQL reachable from the internet.
- A waiter having to choose themselves on every order in main-system mode.

---

## Part 1 — Local MySQL + offline sync

### 1.1 Deployment

```
Restaurant LAN / Wi-Fi (private)
 ├── Client PC (fixed IP, e.g. 192.168.1.10)
 │     ├── MySQL 8  (port 3306, LAN only)
 │     └── POS.exe  → connects to 127.0.0.1
 ├── Other counter PCs → POS.exe → 192.168.1.10:3306
 └── Waiter phones (Android / iOS) → 192.168.1.10:3306 over Wi-Fi
```

- **Driver:** `mysql_client` (pure Dart). It supports MySQL 8's default auth and runs on Android, iOS and Windows. Flutter web is **not** supported in local mode.
- **Local database on each device:** `sqflite` on phones, `sqflite_common_ffi` on Windows (ship `sqlite3.dll`).
- **Installation** is done by **our team**, not the client.

### 1.2 Choosing Cloud or Local
- First launch shows **"Cloud"** or **"Local server"**.
  - **Cloud** → today's Supabase login, unchanged.
  - **Local server** → device setup (1.3).
- The choice is saved on the device. Changing it later needs the admin PIN.
- Code: a third backend, `LocalMySqlBackend`, implements the existing `PosBackend` interface. Screens keep calling `Backend.*`, and `SupabaseBackend` is not modified.

### 1.3 Device setup (our team, admin-PIN protected)
- Fields: server IP, port (default 3306), database name, MySQL user, password.
- A **Test connection** button.
- **Register device:** assigns a device name and a **bill prefix** (P1, P2 for phones; D1, D2 for desktops), stored in a MySQL `devices` table.
- The MySQL password is kept in **secure storage**: Keychain, Android Keystore, or Windows Credential Manager.

### 1.4 Who owns which data

| Data | Direction | Offline behaviour |
|---|---|---|
| Bills, bill items, KOTs, KOT items, covers, table sessions, stock movements, cancel slips | Device → MySQL (push) | Created offline and queued |
| Items, variants, prices, item groups, tables, users, permissions, recipes, raw materials, waiter allocation, company settings | MySQL → device (pull) | Readable offline. **Editing requires a server connection.** |
| Table status (busy / free / bill printed) | Both ways | Offline shows a "may be out of date" banner |

### 1.5 Sync rules
- **IDs:** UUID generated on the device, so a resend never duplicates.
- **Push:**
  - **When:** every 30–60 s, right after each KOT or bill, and when the connection returns.
  - **How:** batches of about 50 rows, one MySQL transaction per batch, `INSERT … ON DUPLICATE KEY UPDATE`.
  - **Order:** parents before children (session → cover → KOT → bill → items).
- **Pull:** `WHERE updated_at > last_pull_at`, table by table, with the last pull time saved per table.
- **Deletes:** never hard-delete synced data. Use `is_active` / `deleted_at`, so devices learn about removals.
- **Conflicts:**
  - Transactions are append-only; edits to a bill are new rows or versioned updates from the device that owns it.
  - For master data, MySQL wins; it's only edited online.
- **Each local table** has `sync_status` (`pending` / `synced` / `failed`), `updated_at` and `device_id`.
- **Failures:** a row that fails three times is marked `failed` and shown on the sync screen, without blocking the rest.

### 1.6 Bill numbers
- Format `<prefix>-<6-digit sequence>`, e.g. `P1-000124`.
- Each device keeps its own counter, so offline bills never collide.
- MySQL enforces `UNIQUE (bill_no)`.

### 1.7 Live screens
- The kitchen display and table status poll MySQL every 3–5 s in local mode. Supabase keeps its realtime updates.
- Opening a table checks MySQL first when online, so two devices don't open the same table.

### 1.8 Login
- The first login on a device needs the server; it pulls users and permissions.
- After that, offline login uses the stored **bcrypt hash**, valid for **7 days** without a successful sync.
- A disabled user or a forced logout takes effect on the next pull.

### 1.9 Stock
- MySQL holds the true stock: `stock_ledger` (add-only) plus a `stock_balance` table updated in the same transaction.
- Devices push stock movements with each bill and with cancel slips.
- The device's stock screen shows the last pulled balance, labelled with its time.

### 1.10 Reports
- Run against MySQL, so they include every device's data.
- Offline, they show only this device's data with a banner: "Offline — showing this device only".

### 1.11 Images
- Items and avatars are compressed on upload to WebP (thumbnail ~200–400 px, ~15–30 KB).
- Stored in a separate `item_images` table (BLOB + content hash), never in the `items` row.
- Each device downloads an image only when its hash changes and keeps it as a file in app storage.

### 1.12 Sync status in the UI
- App-bar indicator: 🟢 Synced · 🟠 "N waiting" · 🔴 Offline.
- The sync screen shows:
  - last push and last pull time
  - pending and failed counts
  - a **Sync now** button
  - a list of failed rows, with retry

### 1.13 Device housekeeping
- Synced transactions older than **7 days** are removed from the device. Pending or failed rows are **never** removed.

### 1.14 Version safety
- MySQL has a `schema_version` table.
- An app whose required version doesn't match refuses to sync and shows "Update app".

### 1.15 Security
- A dedicated MySQL user `pos_app`:
  - allowed only from `localhost` and `192.168.x.%`
  - granted `SELECT`, `INSERT`, `UPDATE` only (no `DROP`, no `DELETE` on bills)
- Port 3306 is open on the LAN only, never on the router to the internet.
- Prepared statements only.
- **Known trade-off:** the MySQL credentials live on devices (in secure storage). That's acceptable on a private LAN, and it's the reason the user is limited.

### 1.16 MySQL schema rules
- InnoDB, `utf8mb4`.
- IDs `CHAR(36)`; money `DECIMAL(12,2)`; quantities `DECIMAL(12,3)`; times `DATETIME(3)` UTC.
- Every table has `company_id`, `created_at`, `updated_at` (`ON UPDATE CURRENT_TIMESTAMP(3)`), `device_id`.
- Index `(company_id, updated_at)` on every pulled table.
- Starting point: `docs/backend-migration/schema.mysql.sql`, extended with the fields in this document.

### 1.17 Backup & Windows
- A daily `mysqldump` via Windows Task Scheduler to a second drive or USB, keeping 30 days.
- An installer (Inno Setup) that includes `sqlite3.dll` and the VC++ runtime, plus a per-machine printer setting.

---

## Part 2 — Waiter ↔ table allocation (Cloud and Local)

Preview: `docs/web-view/waiter_allocation_preview.html`

- **Waiter mode** setting per restaurant:
  - **Each waiter on own device** (default, today's flow, unchanged)
  - **One main system**
- Allocation is used **only in main-system mode**.
- **Main-system mode:**
  - One common counter user sees **all tables, with the waiter name** on each.
  - The waiter takes the order at the table, then the counter person picks the table and enters it.
  - The bill's waiter = **the table's waiter**; entered by = the counter user.
- **Change waiter** re-assigns the table **permanently**, and a running order moves with it.
- A table with **no waiter** shows "No waiter", with an optional **Assign** button (also permanent).
- Allocation stays **fixed until changed**, with no daily or shift reset.
- **Guests (pax):** optional, default 1.
- **Saved on each KOT and bill:** `waiter_id`, `waiter_name`, `pax`, `entered_by`.

## Part 3 — Counter order & billing flow (main-system mode) — LOCKED

Preview: `docs/web-view/counter_order_flow_preview.html`

- A **free table** goes straight to the menu as Cover 1. A busy table opens a panel with its covers and **＋ New cover**.
- Waiter chips highlight a waiter's tables (others dim, never hidden). On desktop, type a table number and press Enter.
- **Covers expand** to show their items, with **＋ Add**, **✎ Edit** and **Bill** buttons.
- **Editing items already sent:**
  - quantities can go up or down
  - reducing or removing asks for a reason once: customer cancelled, wrong item, not available, or quality complaint
  - the kitchen gets a **CANCEL slip** and stock is returned
  - edits are allowed until settled
- **Bill a cover** on its own, or **Bill whole table**, where you:
  - tick which covers to include
  - choose **one combined bill** (totals per cover shown) or a **separate bill per cover** (one bill number each)
- **Discount:** None, 5%, 10%, 15%, or **Custom** (% or ₹). A ₹ discount is shared in proportion across separate bills.
- **Payment:** Cash, UPI or Card (one per bill). For cash, the screen calculates the change.
- **Print bill only** (the table turns yellow, "Bill printed"; editing afterwards needs a reprint) or **Settle & Print**.
- A paid cover stays greyed with **Reprint**. The table frees when every cover is paid.
- Corrections after settling go through the existing Bills screen.
- **Keyboard:**
  - `/` search
  - `Esc` back
  - `Ctrl+Enter` send KOT
  - `Enter` settle
  - `1`–`5` pick a waiter

## Part 4 — Reports — LOCKED

Preview: `docs/web-view/waiter_table_reports_preview.html`

- **Filters:** Today, Yesterday, Last 7 days, This month, Last month, Custom; section.
- **Summary boxes:** net sales, bills, guests, avg per guest, table sittings.
- **Waiter-wise sales:**
  - bar chart (Sales / Guests / Avg per guest)
  - sortable table: bills, tables, guests, sales, discount, avg bill, avg per guest, share, with a **No waiter** row
  - **day-by-day trend** (hour-by-hour for a single day)
- **Table-wise covers:**
  - floor map shaded by Guests / Covers / Sales / Avg per guest
  - sortable table: sittings, covers, guests, sales, guests per sitting, avg per guest
- **Click any bar, square or row** to see that waiter's or table's bills.
- **Rules:**
  - Sales = after discount, **before GST** (may be revisited).
  - Cancelled bills are excluded, with the count shown.
  - The waiter comes **from the bill**, not the current allocation.
- **Print:** A4 by default, A5 optional; portrait or landscape; "with charts" or "table only". Excel export.
- **Waiter colours:** fixed and colourblind-checked — Ravi blue `#257de0`, Suresh orange `#f47230`, Priya green `#00b894`, Arun yellow `#f2a600`, Meena pink `#ee7fac`, No waiter grey. In the real app, colours are assigned by waiter order, not name, and must be identical on every screen.
- **Indexes:**
  - `bills (company_id, created_at, waiter_id)`
  - `bills (company_id, created_at, table_id)`

---

## 5. New data fields (both Supabase and MySQL)

| Table | New fields |
|---|---|
| `company_settings` | `waiter_mode` (`own_device` default \| `main_system`) |
| `dining_tables` | `allocated_waiter_id` (nullable) |
| `table_sessions` | `waiter_id`, `pax` |
| `kots` | `waiter_id`, `entered_by`, `kind` (`order` \| `cancel`), `cancel_reason` |
| `bills` | `waiter_id`, `waiter_name`, `table_name`, `pax`, `cover_count`, `discount_type` (`%`/`₹`), `printed_at`, `device_id` |
| `devices` (local only) | `id`, `name`, `bill_prefix`, `last_seen_at`, `app_version` |
| `item_images` (local only) | `item_id`, `hash`, `data`, `updated_at` |
| `schema_version` (local only) | `version` |

---

## 6. Decisions made by the builder (check these)
1. Offline login valid for **7 days** without a sync.
2. Synced data kept on the device for **7 days**.
3. Push every **30–60 s**; kitchen and tables poll every **3–5 s**.
4. Bill prefixes: **P** for phones, **D** for desktops.
5. Waiter colours assigned in a fixed order from the validated palette.
6. Excel export format: one sheet per report, matching the on-screen table.

## 7. Left to the build plan
- The exact MySQL DDL and sqflite schema (reviewed as a document before coding).
- Polling vs push optimisation for the kitchen screen.
- Thermal-printer specifics per device.
- HTML previews of: Cloud / Local choice, device setup, sync indicator and sync screen, offline banners.

## 8. Order of work
1. Commit current work; create branch `feature/local-mysql`.
2. MySQL schema and indexes document → review → lock.
3. HTML preview of the setup and sync screens → review → lock.
4. Build plan (step by step, each step tested in **both** Cloud and Local mode).

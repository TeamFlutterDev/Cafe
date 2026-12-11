# RasaBhojan — Progress & Handoff

**Read this first.** It says what is done, what is next, and where everything is.
**Last updated:** 2026-12-11 (**Dashboard** screen built in Flutter from `dashboard_preview.html`, with `dash.view` / `dash.money` access. 536 tests pass; not yet tried against a real MySQL or Supabase. Committed, not pushed.)

> **Rule for anyone continuing (person or AI):** after finishing any task, update
> this file: the status table, the log at the bottom, and "Next action".

---

## 1. Next action

**Try Roles & Access** (menu → Admin → Roles & Access). Cloud: run the "Roles & user access" SQL (Supabase doc §11) on the test project first. Local: an existing database needs **Install tables** again (schema version 2). Sign in as admin, then as a waiter and a cashier, and check the menu, buttons and manager approval. **Existing users now follow the built-in role access**, so check each person's access before real use.

- **Pending (HTML preview ready — use later when ready to code):** **Local-first Login & Guided Onboarding** (`login_local_setup_preview.html`): temporarily comment out Cloud server selection/registration, open straight to Login with a top Local Storage setup bar (PIN → MySQL IP/Port/User/Pass auto-discovery without asking DB name for existing clients → Error 1049 1-click DB + tables creation & minimal Company/Admin for fresh PCs → silent auto-assigned `D1`/`P1` device code), and show a post-login marketing onboarding banner for new empty restaurants (Company Master → Menu Items → Tables → Staff/Printer) without affecting existing cafes.

0. **Try Local mode DB create, connect & login + Offline/Sync on Windows** (Steps 10 & 11): pull `feature/local-mysql` on Windows, create an empty schema in MySQL Workbench, launch the app → Local server → PIN (`1234` in debug) → enter MySQL details → Test connection → Install tables (adds `device_sync_status`) → Create restaurant & first admin → Register device (`D1`) → Sign in → disconnect Wi-Fi/MySQL → take orders/KOTs/bills offline (`🟠 N waiting` / `🔴 Offline`), reconnect → tap **Sync now** (or wait 45 s) → check **Sync & Offline** and **Admin → Settings → Devices**.
1. **User (when ready for Supabase):** run the Step 2, Step 3, Step 4, and Step 5 SQL **in that order, on a TEST Supabase project first** (see §7a) — `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md`, **section 11**.
2. **User:** open the app to review:
   - **Admin → Categories & Sections** (once Step 2 SQL is run),
   - **Admin → Settings** (tabs ① & ⑤; shows defaults and saves per-device options even before SQL is run),
   - **Admin → User Master / Table Master** (`Is waiter`, colour slots, permissions, table allocation) and **Tables & KOT** with `Waiter mode = One main system` (table-number jump, free table → Cover 1 menu, edit sent items + Cancel KOT, pre-bill yellow state, combined/separate cover billing, and reprint).
3. Fix whatever is found.
4. **Try printing on real printers** (Step 8): one LAN thermal printer first (Admin → Printing → add it → Save & test print), then set the KOT routing and this device's bill printer, then send a KOT and settle a bill. Bluetooth and installed-USB printers have never been run.
5. **Try Step 9** (menu → **Reports**) on real data: compare totals with Bills & History for the same dates, then try Print (A4/A5) and Excel. Run the Step 3–5 SQL first, then the Step 9 index. After the user's OK this is the Cloud release point.
5. Step 6 also needs the **Step 6 SQL** (independent of 3–5) and a try-out: Admin → **Menu Timings**, tick timings on an Item Group, then the POS timing chip.

- **Pending (HTML preview, 2026-12-11):** `dashboard_preview.html` Active Orders panel redesigned as compact two-line rows (status-coloured table chip, dish, waiter + time, amount, Ordered→Cooking→Ready→Billed stepper); Floor Plan rows, Kitchen and Waiters scroll sideways, demo data 40 tables / 20 waiters. Awaiting user review; no Flutter code changed.
  - **User rule for this design (keep when building in Flutter):** unfiltered Floor Plan rows scroll sideways; when filtered (area, status or search) the tables wrap downwards, with column count following the S/M/L table size. Active Order cards stay small.

### Dashboard (2026-12-11)
- Code: `lib/features/dashboard/`, `lib/models/dashboard.dart`, `lib/core/backend/dashboard_queries.dart` (+ `getDashboardSummary` on every backend). No schema change.
- Access: `dash.view` (Admin, Manager), `dash.money` (sales, till, payment split, last bills, waiter sales). A restaurant that saved its own Manager role must tick it once.
- Differs from the preview: no Hot/Bar/Bake chips (tickets store no station); status strip shows server + sync; waiters show Floor/Off from login; Takeaway filter stays empty (no open takeaway orders); Till is this device's register.
- Open: kitchen tickets still use `getActiveKots`, whose "today" starts at UTC midnight (5:30 AM IST). Try on MySQL, offline, Supabase and Windows.

---

## 2. What the project is

Flutter restaurant/cafe POS. Runs today on **Supabase (Cloud)**. We are adding:
- new features for both modes: waiter allocation, counter flow with covers, billing, item timings, settings, direct thermal printing, new reports;
- a **Local mode**: the app connects **directly** to the restaurant PC's MySQL 8 over LAN (**no backend server**), offline-first with sqflite, also built as a Windows .exe.

State management: Riverpod. All data goes through `lib/core/backend/backend.dart` (facade) → `PosBackend` → `SupabaseBackend` (→ `lib/core/services/supabase_service.dart`) or `RestBackend`.

## 3. How the user wants to work

- Simple, plain English answers.
- **Do not code until asked.** For new UI: HTML preview first → user says "lock" → only then build.
- **Locked previews must not be changed** unless the user asks.
- **The existing Supabase flow must not break.** Database changes are additions only.
- Do not test the old app flow (user: it already works). Test what you add.
- Supabase SQL goes into the Supabase md file; **the user runs it**.
- One feature at a time (data → screen → test), then wait for the user's OK.
- Commit only when asked.
- If a `flutter run` is already running, hot-restart it after code changes (`kill -USR2 <pid>`).

---

## 4. Documents and previews

### Requirements and design (`docs/superpowers/`)
| File | What it holds |
|---|---|
| `plans/2026-12-05-build-roadmap.md` | **Step-by-step plan, Steps 0–12** with detail per step |
| `specs/2026-12-05-local-mysql-offline-sync-design.md` | Main requirements: local mode, sync, waiter, counter flow, reports |
| `specs/2026-12-05-local-mysql-schema-design.md` | New local MySQL schema, indexes, sqflite mirror |
| `specs/2026-12-05-supabase-additive-changes.md` | Supabase changes; **§11 = SQL to run per step** |
| `specs/2026-12-05-configuration-design.md` | All settings: numbering, printers, layouts, tax, security, backup |

### UI previews (`docs/web-view/`, open in a browser) — all LOCKED
| File | Screens | Built in Flutter? |
|---|---|---|
| `waiter_allocation_preview.html` | Waiter mode, table allocation | Built (Step 4) |
| `counter_order_flow_preview.html` | Find table → cover → items → KOT → bill | Built (Step 5) |
| `waiter_table_reports_preview.html` | Waiter-wise sales, table-wise covers, print A4/A5 | Built (Step 9) |
| `local_mode_setup_preview.html` | ① Cloud/Local setup ② sync ③ categories/sections/timings ④ item/table/user forms ⑤ POS timing chip | Part of ③ and ④ (categories/sections + user/table waiter & permissions built) |
| `settings_config_preview.html` | Bill/KOT numbers, printers, routing, layout, tax & others | Tabs ① & ⑤ built (Step 3); tabs ②–④ built as **Admin → Printing** (Step 8) |
| `login_local_setup_preview.html` + `promo_commercial.mp4` (project root, **Pending**) | Local-first login (Cloud temporarily commented out), top Local Storage setup (auto-discover DB / Error 1049 1-click DB+tables / minimal Company+Admin / silent `D1`/`P1` device code), 30s white-grid Apple-Reveal 3D promo (Light UI Desktop + Mobile for POS, Tables & KOT, Kitchen Monitor + Bell, Reports table) + Option A `promo_commercial.mp4` + Option B Veo/Runway prompts, post-login onboarding banner | **Pending — HTML/MP4 preview only; not built in Flutter yet** |

Other previews in that folder (login, chime sounds, recipe editor, bills history, kitchen monitor, stock) are from earlier work and are not part of this plan.

---

## 5. Status

| Step | Work | Status |
|---|---|---|
| 0 | Branch + backup + test project | **Skipped** (user went straight to Step 1/2; branch `feature/local-mysql` created at first commit) |
| 1 | Supabase additions | **SQL written per step** in §11 of the Supabase md. Steps 2–8 blocks exist. Nothing run yet |
| 2 | Categories & Sections | **Code written**, analyzer + tests pass. **Not run against the database, not seen in a running app, not user-approved** |
| 3 | Settings & bill/KOT numbering | **Code written**, analyzer + 13 new tests pass. **Not run against Supabase yet (waiting for Step 3 SQL)** |
| 4 | Waiters & allocation | **Code written**, analyzer + 9 new tests pass. **Not run against Supabase yet (waiting for Step 4 SQL)** |
| 5 | Counter flow, covers & billing | **Code written**, analyzer + 12 new tests pass. **Not run against Supabase yet (waiting for Step 5 SQL)** |
| 6 | Item timings | **Code written**, analyzer + 30 new tests pass (118 total) + web build OK. **Step 6 SQL not run; not seen in a running app** |
| 7 | Kitchen updates (per-device chime, cancel slips) | **Code written**, analyzer + new tests pass + web build OK. **Not seen in a running app; no sound tested on a real device; needs Step 5 SQL for cancel slips** |
| 8 | Direct printing + KOT routing + layouts | **Code written**, analyzer + 102 new tests pass (252 total) + web build OK. **No real printer tried; Bluetooth and USB paths untested; Step 8 SQL not run** |
| 9 | New reports | **Code written**, analyzer + tests pass (322, 113 skipped) + web build OK. **Not run on real data; print and Excel not tried on a device** → Cloud release point after user OK |
| RBAC | Roles & user access | **Code written**, analyzer + tests pass (with MySQL 9.6; one test expects MySQL 8). **Not tried in a running app or on Supabase** |
| 10 | Local MySQL (online) | **DB setup, connectivity, Server switch, device reuse, `pos_app` restricted user, `media` table & login entry flow ready** (schema v3; code + widget/unit tests pass; 4 s `TablesScreen` polling added in Step 11). **Pending:** Windows MySQL Workbench manual check, full POS/KOT/billing/image click-through in Local mode, and phone/client-PC run |
| 11 | Offline + sync | **Code written**, analyzer + tests pass (408 total, 117 skipped) + web build OK. **Not yet tried against a real MySQL server / Windows / phone** |
| 12 | Windows exe + installer + backup | Not started |
| — | Local-first Login + Top Setup + Post-Login Onboarding Banner | **Pending — HTML preview created** (`login_local_setup_preview.html`). No Flutter/Dart code written yet; saved for later implementation |

### Pending next-time plan: Local-first Login & Guided Onboarding (`login_local_setup_preview.html`)
| Target File | Planned Change (when user asks to code) |
|---|---|
| `lib/main.dart`, `lib/core/local/app_bootstrap.dart` | Temporarily comment out Cloud auto-selection (`AppMode.cloud`, `looksLikeExistingCloudInstall()`) and launch straight into `LoginScreen` instead of gating on the `SetupFlow` welcome screen; support unconfigured local startup so Login renders first with form locked |
| `lib/features/auth/presentation/login_screen.dart` | Add the **top Local Storage configuration banner** (Not Configured → `Configure Local Storage`, Configured → server/device summary + `Change Local Setup`); keep Username/Password/Sign In locked until local setup completes; temporarily comment out Cloud `"Register your company"` footer |
| `lib/core/local/local_db.dart`, `lib/core/local/local_setup.dart` | Connect with **IP + Port + MySQL User + Password only** (`databaseName: null`) and scan `information_schema` (ignoring system DBs): (a) **1 RasaBhojan DB** (`schema_version` + `company_master`) → auto-select; (b) **Multiple RasaBhojan DBs** → return list for restaurant picker + `+ Create New DB`; (c) **Empty DBs (`0` tables)** → offer clickable install-tables list or new DB; (d) **No DB / Error `1049`** → prompt for new DB name (not hardcoded `'cafe'`) + 1-click `CREATE DATABASE IF NOT EXISTS` & `LocalSchema.apply`; keep optional manual DB name fallback for restricted MySQL users |
| `lib/features/setup/setup_flow.dart` | Temporarily comment out the `_Welcome` Cloud card; open Setup modal/flow from the Login top banner (PIN → MySQL connect & `information_schema` auto-detect / multi-restaurant picker / 1-click DB+tables → Minimal Company & Admin if new); **remove manual PC-vs-Mobile device step** and auto-assign `D1`/`P1` + `device_id` silently from `defaultTargetPlatform` (customizable later in `Admin → Settings`) |
| `lib/home_shell.dart` (+ new promo & onboarding banner widgets) | On **first-ever Admin login** after fresh DB setup, play a skippable **15-second animated Product Promo** (Scene 1: Fast POS & Quick Bill; Scene 2: Table-wise & Cover billing + Edit Sent / Cancel KOT; Scene 3: Quick Bill / Table KOT → Cooking Pan toss + fire animation + Kitchen Monitor KOT receipt + `bell` chime sound; Scene 4: Thermal Print, Menu Timings, Reports, Offline LAN Sync — plays once with **Skip Promo →**). Then show the **marketing-style 4-step Onboarding Banner** (`Company Master` → `Menu Items` → `Table Master` → `Staff & Printing`) **only when** an Admin logs into a new restaurant with 0 menu items / incomplete company profile; once items & company details exist (or after logout & re-login), both promo & banner stay hidden, and existing cafes never see them. Non-admin Cashiers do not see Admin master setup buttons. Logout only clears the user session — `AppModeStore` keeps Local Storage setup saved |

### Step 2 details (what was built)
| File | Change |
|---|---|
| `lib/models/master_lists.dart` | New: `ItemCategory`, `TableSection`, name validation, sorting, `isMissingTableError` |
| `lib/features/admin/presentation/category_section_master_screen.dart` | New screen: add / rename / hide / drag-reorder, colours, usage counts, "run the SQL first" state |
| `lib/home_shell.dart` | Menu entry "Categories & Sections" |
| `lib/features/admin/presentation/item_master_screen.dart` | "Section" → **Category** drop-down when categories exist; saves `category_id`, keeps `section_label` |
| `lib/features/admin/presentation/table_master_screen.dart` | Section chosen from the list; saves `section_id`, keeps `section` |
| `lib/core/backend/{pos_backend,backend,supabase_backend}.dart`, `rest/rest_backend.dart`, `services/supabase_service.dart` | get/save categories and sections; `sectionId` on create/update table |
| `test/master_lists_test.dart` | 13 tests |

**Left over from Step 2:**
- The REST endpoints (`/item-categories`, `/table-sections`) have no server behind them.

### Step 3 details (what was built)
| File | Change |
|---|---|
| `docs/superpowers/specs/2026-12-05-{local-mysql-schema-design,supabase-additive-changes}.md` | Updated both schema docs with `company_settings`, `number_series`, `printer`, `printer_route`, `print_config` additions and configurable Bill/KOT numbering; added Step 3 SQL + `next_series_number` RPC to §11 |
| `lib/models/company_settings.dart` | New: `CompanySettings`, enums/approval rules, business-day cut-off, 1 April FY rollover, Bill/KOT formatting & period-key helpers |
| `lib/core/services/device_settings_service.dart` | New: per-device `SharedPreferences` store (`deviceCode`, kitchen chime enabled/sound/cancel sound/repeat) |
| `lib/core/backend/{pos_backend,backend,supabase_backend}.dart`, `rest/rest_backend.dart`, `services/supabase_service.dart`, `providers/providers.dart` | `getCompanySettings`, `saveCompanySettings`, `getNumberSeries`, `companySettingsProvider`; `createBill` & `saveOrderWithKot` use configured numbering + `next_series_number` RPC when Step 3 SQL exists and fall back to legacy numbering until then |
| `lib/features/admin/presentation/settings_screen.dart`, `widgets/settings_{widgets,numbering_tab,other_tab}.dart`, `widgets/admin_ui.dart`, `lib/home_shell.dart` | New **Settings** screen (tabs ① Bill & KOT numbers and ⑤ Tax & other settings), non-blocking defaults banner when Step 3 SQL isn't run yet, mobile-safe responsive rows, menu entry under Admin Masters |
| `test/{company_settings_numbering,settings_screen}_test.dart` | 13 new unit + widget tests (FY rollover, formatting, missing-SQL banner, validation, discard, dark mode, 390px mobile) |

**Left over from Step 3:**
- Tabs ②–④ (Printers, KOT routing, Bill & KOT receipt layout) were built in Step 8 as Admin → Printing.
- The REST endpoints (`/company/settings`, `/company/number-series`) have no server behind them.

### Step 4 details (what was built)
| File | Change |
|---|---|
| `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md` | Added **Step 4 — Waiters & Table Allocation** SQL to §11 (`is_waiter`, `color_slot`, `sort_order`, 4 new `user_permission` columns, `allocated_waiter_id`, `waiter_id` / `waiter_name` / `entered_by` on orders/bills, and backfill) |
| `lib/models/waiter.dart`, `lib/models/models.dart` | New `waiter.dart` (8-colour palette, deterministic waiter ordering, slot allocator, `resolveTableWaiter`); added `isWaiterEligible`, `colorSlot`, `sortOrder`, `canChangeWaiter` / `canGiveDiscount` / `canCancelItems` / `canReprint`, and `CafeTable` waiter/session fields |
| `lib/core/backend/{pos_backend,backend,supabase_backend}.dart`, `rest/rest_backend.dart`, `services/supabase_service.dart`, `providers/providers.dart` | `assignTableWaiter` (permanently assigns table + moves running `table_session` / open `bill_master` / `kot_master`), waiter & `entered_by` on `saveOrderWithKot` / `createBill`, `companyWaitersProvider`, missing-column retry fallbacks so existing flow works before SQL run |
| `lib/features/admin/presentation/{user_master_screen,table_master_screen}.dart` | User Master: `Is waiter` switch, 8-colour picker, and 4 new permissions; Table Master: `Order`, `Allocated waiter` chips, waiter badge on tiles, and **Allocate waiters** bulk dialog |
| `lib/features/orders/{tables_screen,order_composer_screen}.dart`, `widgets/{tables_floor,table_panel,cart_pane,waiter_picker_dialog}.dart` | When `waiter_mode = main_system`: waiter filter chips that dim non-matching tables, coloured stripe & waiter name on table tiles, Waiter row + `Change` / `Assign` picker dialog in Table Panel and Cart Pane (`own_device` mode unchanged) |
| `test/waiter_allocation_test.dart` | 9 unit + widget tests (models, palette slots, table waiter resolution, `own_device` vs `main_system` dimming, `TablePanel`/`CartPane`/`WaiterPickerDialog`) |

**Left over from Step 4:**
- `Waiter` column/filter on the REST API (`/tables/:id/waiter`) has no server behind it.
- Tap-table-goes-straight-to-menu (free table skips side panel) and table-number jump box moved into Step 5 (`Counter flow`) — now built.

### Roles & user access (what was built)
| File | Change |
|---|---|
| `lib/models/access.dart` | 52 actions, built-in roles, effective access rules |
| `lib/core/access/{access_guard,access_store}.dart` | `ensureAccess` + manager approval dialog; load/save |
| `lib/features/admin/presentation/roles_access_screen.dart`, `widgets/access_editor.dart` | **Admin → Roles & Access**: Roles, User access, What they see |
| `lib/home_shell.dart` and screens | Menu and actions follow access; old `permissionsProvider` removed; User Master's switches replaced by role choice (incl. custom roles) |
| `lib/core/backend/*`, `assets/sql/local_schema.sql` | Two new tables (`access_role`, `user_access`), `verifyPassword`; local schema version 2 |

Design: `superpowers/specs/2026-12-07-roles-access-design.md`.

**Left over:**
- Checks are in the app only; the database does not enforce them.
- Most denied actions show a message when tapped; only some buttons are hidden.
- The Settings "manager approval" switches for reprint and cancel-after-print are still not applied; use the role's "Ask manager" instead.
- No delete or rename for roles.
- The REST backend has no endpoints for roles, and nobody can approve there.

### Step 9 details (what was built)
| File | Change |
|---|---|
| `lib/models/sales_report.dart` | Pure calculations: bills from `getBills` rows, date presets, waiter/table summaries, trend, paged loading |
| `lib/features/reports/sales_reports_screen.dart`, `report_data.dart`, `widgets/{waiter_report_view,table_report_view,sales_report_parts}.dart` | New **Reports** menu entry (permission `canViewReports`): two tabs, filters, summary boxes, bar chart, sortable tables, trend, floor map, bill drill-down |
| `lib/features/reports/report_pdf.dart` | Print A4/A5, portrait/landscape, with or without charts |
| `lib/features/reports/xlsx_writer.dart`, `widgets/report_file*.dart` | Excel export written without a new package. Web downloads, computers save to Downloads, phones open the share sheet |
| `pubspec.yaml`, `macos/Runner/*.entitlements` | `path_provider` made a direct dependency (same version); macOS may write to Downloads |
| `test/{sales_report,sales_reports_screen,xlsx_writer}_test.dart` | New tests |

**Rules as built:** sales = subtotal − discount (before GST). Only settled bills count (open bills are left out, so totals can differ from Bills & History). Cancelled bills are left out and counted. A combined bill is one bill with its guests counted once. Dates are calendar dates of `bill_date`, not the business-day cut-off. The table tab leaves out takeaway bills. Old bills without `pax` count 0 guests.

**Left over from Step 9:**
- The offline "this device only" banner comes with Step 11.
- Excel sharing on Android uses the PDF share call; untested on a phone.

### Step 11 details (what was built)
Offline-first SQLite mirror (`sqflite` on phones, `sqflite_common_ffi` + `sqlite3_flutter_libs` on Windows/macOS/Linux) + push/pull sync engine + Sync & Devices UI matching `docs/web-view/local_mode_setup_preview.html` (Tab ②).

| File | Change |
|---|---|
| `pubspec.yaml` | Added `sqflite`, `sqflite_common_ffi`, `sqlite3_flutter_libs` |
| `assets/sql/local_schema.sql` | Added `device_sync_status` table (32 `CREATE TABLE` statements total; `IF NOT EXISTS` so safe on existing v2 DBs) |
| `lib/core/local/{sqlite_factory*,offline_db}.dart` | SQLite mirror (30 schema tables + `sync_outbox` + `sync_meta`), bool/JSON/UTC conversions, named SQL compiler, 7-day purge of synced transactions (never deletes `pending`/`failed` rows) |
| `lib/core/local/offline_sync_models.dart` | `SyncConnectionState`, `SyncMutation`, `SyncOutboxItem`, `DeviceInfo`, `SyncSnapshot`, `isOfflineError` |
| `lib/core/local/{offline_store,offline_store_reads,offline_store_writes}.dart` | Local SQLite reads & offline transaction writes (KOTs, edit-sent/Cancel KOT, covers, billing, stock ledger deductions/reversals), local `number_series` with Common → device-series fallback (`forceDeviceCode: true`), offline bcrypt login with `offlineLoginDays` (7-day) limit |
| `lib/core/local/sync_engine.dart` | `SyncRemote` + `MysqlSyncRemote`, batch push in parent→child MySQL transactions (3 tries → `failed` without blocking others), delta pull (`updated_at > last_pull_at`, outbox-locked ID protection, full-reconcile for `printer_route`/`item_menu_session`/`variant_recipe`), `schema_version` check (`"Update app"`), 45 s auto-sync, device heartbeat |
| `lib/core/backend/local/synced_local_backend.dart` | `PosBackend` wrapper wired in `AppBootstrap`: offline-first transaction saves + immediate push, online-first master/report reads with SQLite fallback, master edits blocked offline, online table-open check before opening a free table |
| `lib/core/utils/network_check.dart` | Skips `google.com` lookup in Local mode so private LANs without internet still work |
| `lib/features/sync/{sync_widgets,sync_screen}.dart`, `lib/home_shell.dart`, `settings_screen.dart`, `tables_screen.dart`, `sales_reports_screen.dart` | App-bar `SyncStatusPill` (`Synced` / `N waiting` / `Offline` / `Update app`), `SyncScreen` (stats, Waiting, Failed + `Retry`, `Sync now`, `Devices`, Rules), **Settings → Devices** tab, offline banners on Tables/Masters/Reports, and 4 s `TablesScreen` polling in Local mode |
| `test/local/{offline_sync_test,sync_ui_test}.dart` | 13 new unit + widget tests (full-day offline queue + sync, Common fallback, 3-try fail + retry, mid-sync drop, outbox lock, schema mismatch, 7-day offline login/purge, master-edit block, Sync pill/screen/390px layout) |

**Left over / untested in Step 11:**
- Tested with in-memory `sqflite_common_ffi` + `FakeSyncRemote`; not yet run end-to-end against a real MySQL 8 server on Windows/Android/iOS.
- On-demand `media` image caching (`LocalMediaStore` + SQLite `media`) added; needs live MySQL round-trip verification.
- Existing v2 MySQL DBs without `device_sync_status` or schema v3 (`media` + nullable `kot_item.bill_item_id`) fall back / upgrade cleanly when **Install tables / Update tables** is run.

### Step 10 details (what was built)

Local mode = the app talks directly to the restaurant PC's MySQL 8 (no backend server). **Online only**; offline + sync is Step 11.

- Schema: `assets/sql/local_schema.sql` (29 tables, 2 stock views, `schema_version`). Same table/column names as Supabase so the app's models are unchanged. Installed from the setup screen (`LocalSchema.split` handles LF and Windows CRLF).
- Connection layer: `lib/core/local/local_db.dart` (pool, transactions, plain-language errors, TLS on, `ApiException` mapping in `api_helper.dart`).
- Backend: `lib/core/backend/local/` (`LocalMySqlBackend implements PosBackend`, split into auth, company, catalog, orders, billing, inventory). Orders, settlement, edit-sent-items and stock movements are single transactions; bill/KOT numbers are taken inside them, so a failed save skips no number. Passwords are bcrypt hashes; `last_login` is millisecond-aligned with MySQL `DATETIME(3)` so `AuthNotifier.validateSession()` never logs the user back out on entry.
- Startup & switching: `lib/core/local/app_bootstrap.dart`, `lib/main.dart` (`AppRoot`), setup screens `lib/features/setup/{setup_flow,setup_pin_dialog}.dart`. A device with an existing Cloud sign-in is never asked. A new or signed-out install sees Cloud / Local once. Web offers Cloud only. `--dart-define=APP_MODE=cloud|local` skips the question. **Admin → Settings → Server** (and Local **Login → Change server**) verify the setup PIN (`SetupPin`) and re-open `SetupFlow` to switch Cloud ↔ Local or change MySQL details. Nothing saved is erased until the new setup is finished, and the first setup screen offers **Cancel and keep the current server** (from Settings you are signed out first, so you sign in again after cancelling).
- Simultaneous saving: the number counter is write-locked at once, and `LocalDb.transaction` reruns a transaction MySQL aborted for a deadlock or lock timeout, so transaction code must not change anything outside the database.
- Setup UX & login polish: `SetupFlow` shows existing restaurant name on reconnect, preserves the Create Restaurant form while typing, previews the next device prefix (`P1`/`D1`) and existing devices, and confirms registration before Login. `LoginScreen` hides Cloud-only company registration in Local mode. `SchemaWarningBanner` also surfaces `LocalDb.unknownColumns`. `macos/Runner/*.entitlements` now includes `com.apple.security.network.client`.
- Setup PIN: removed (2026-12-11). Local setup and Change server no longer ask for one; `SETUP_PIN_HASH` is not used.
- Tests: `test/local/` (`setup_flow_test.dart`, `app_mode_test.dart`, `app_bootstrap_test.dart`, etc.). MySQL integration tests run when MySQL is available: `CAFE_TEST_MYSQL_PORT=<port> flutter test -j 1 test/local` (`-j 1` is required: the files share one database). Without it those MySQL tests are skipped.

**Pending in Step 10:**
- **Manual check on Windows + MySQL Workbench:** create empty DB → connect → install tables → create restaurant → register device (`pos_app` option + device reuse) → sign in → test `Settings → Server` switch and full POS/Tables/KOT/Billing/Kitchen/image-upload flow in Local mode.
- **Phone / multi-device test:** never run on Android/iOS over Wi-Fi or against a client's server yet.
- **Company self-registration:** Cloud-only by design (hidden in Local mode).

### Step 8 details (what was built)
All new code is in `lib/features/printing/`.

| File | Change |
|---|---|
| `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md` | **Step 8 SQL** in §11: `printer`, `printer_route` (keyed by lower-case **category name**, not id), extra columns on the existing `company_print_config` |
| `receipt_doc.dart`, `receipt_render.dart` | Paper-independent receipt model (text, pair, rule, QR, blank); fixed-width row layout shared by PDF and the on-screen preview |
| `escpos_encoder.dart` | ESC/POS bytes: bold, double size, invert, alignment, QR (`GS ( k`), cut, cash drawer, beep. Plain ASCII only (₹ → `Rs`, other scripts → `?`) |
| `receipt_layouts.dart`, `sample_receipts.dart` | Bill (Regular / Composition / No GST, FSSAI, HSN, tax breakup, UPI QR with amount, NOT PAID, DUPLICATE, footer), KOT and CANCEL slips — match the locked Settings preview |
| `kot_routing.dart` | One printer or by category; slips numbered "1 of 2"; fallbacks to the default printer |
| `print_models.dart` | `PrinterConfig`, `PrinterConnection` (lan, usb, bluetooth, system), `PrintFlags` (uses the live `company_print_config` column names where they exist) |
| `printer_transports.dart` | **LAN** (raw TCP, port 9100, tested against a real local socket), **Bluetooth** (`print_bluetooth_thermal`), **USB = a printer installed on a Windows/Mac/Linux computer** (PDF via `printing`, no dialog), **System dialog** |
| `print_queue.dart`, `print_service.dart` | A printer that is off keeps the slip (saved on the device, survives restart, retried every 30 s, dropped after 12 h); the print dialog is never queued; copies; cash drawer only on cash bills |
| `print_coordinator.dart` | Loads printers + layout, routes and prints KOTs / CANCEL slips / bills; **does nothing when no printer is set up**, and never blocks an order |
| `bill_printing.dart` | Turns computed bill groups into print data; thermal bill printing with PDF fallback |
| `printing_providers.dart` | `printersProvider`, `printSetupProvider`, `printIdentityProvider`, `printServiceProvider`, `printCoordinatorProvider` |
| `ui/printing_screen.dart`, `printers_tab.dart`, `routing_tab.dart`, `layout_tab.dart`, `receipt_preview.dart` | New **Admin → Printing** screen with three tabs (Printers · KOT routing · Bill & KOT layout) and a live paper preview |
| `ui/print_queue_banner.dart`, `lib/home_shell.dart` | Red banner "N slips waiting — printer can't be reached" with Retry now / Discard |
| `lib/features/orders/order_composer_screen.dart`, `tables_screen.dart` | KOT, extra-items KOT and CANCEL slip are printed after Send (in the background, with a toast) |
| `lib/features/orders/widgets/counter_bill_dialog.dart` | Bill print uses this device's bill printer if set; otherwise the old PDF print runs unchanged |
| `lib/core/services/device_settings_service.dart` | `billPrinterId` (per device) |
| `lib/core/services/supabase_service.dart`, `backend/*` | printer / route / print-config CRUD; `saveOrderWithKot` now also returns `kotNumber` |
| `ios/Runner/Info.plist`, `pubspec.yaml` | Bluetooth + local-network usage text; `print_bluetooth_thermal` added |
| `test/printing/*` | 102 tests |

**Decisions made while building (not asked):** USB means "installed printer" (PDF through the driver) — raw USB ESC/POS is not built; KOTs never go to an A4 / System-dialog printer; routing is by category **name**; "Mark reprints DUPLICATE" is always on; the printing screen is its own menu item rather than tabs inside Settings (the Settings tab strip points to it).

**Left over from Step 8:**
- **Nothing has been tried on a real printer.** Bluetooth (esp. Android 12+ runtime permission — the app only checks it, doesn't ask) and installed-USB printing are completely untested.
- No automatic KOT printing for the older POS screens (they don't create KOTs).
- `auto_print_bill` is stored but not used (the bill button itself prints).
- REST endpoints (`/printers`, `/printer-routes`, `/print-config`) have no server behind them.
- macOS entitlements / Windows Bluetooth were not checked.

### Step 7 details (what was built)
| File | Change |
|---|---|
| `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md` | **Step 7 SQL** in §11 (one index; needs Step 5 for the cancel-slip columns) |
| `lib/models/models.dart` | `KotMaster` now has `kind`, `cancelReason`, `seenAt`, `waiterId`, `isCancel` (old rows = normal orders) |
| `lib/features/kitchen/kitchen_alerts.dart` | New, pure and tested: sound file per choice, cancel alert vs chime ("Same as chime"), arrivals split into orders / cancels, repeat timing (every 20 s), which tickets are still ringing |
| `lib/features/kitchen/kitchen_screen.dart` | Chime on/off is **saved per device** (was lost on restart); plays the sound chosen in Settings; **different alert for CANCEL slips**; **repeats until the ticket is acknowledged** when that setting is on; "late after" comes from the company setting (label `Urgent Nm+`); tapping or acting on a ticket marks it seen |
| `lib/features/kitchen/widgets/kds_ticket_card.dart`, `kds_style.dart`, `kds_prep_rail.dart` | Red **CANCEL** ticket (reason, `− qty item`, single "Got it — stop making this", then "Clear"); `computeSlaTier(lateMinutes:)` (default 10 = old behaviour; screen passes the setting, default 15); cancel slips are not counted as prep work in the All-Day rail |
| `lib/core/backend/*`, `services/supabase_service.dart` | `markKotSeen` (stamps `seen_at` once; best effort, never blocks) |
| `assets/sounds/`, `pubspec.yaml` | `bell`, `soft_chime`, `alarm` (from the chime preview) and a generated `buzzer`; the whole folder is registered |
| `test/kitchen_alerts_test.dart`, `test/kitchen_cancel_card_test.dart` | 19 tests |

**Behaviour changes to know about:** the default chime sound is now **Bell** (Settings default), not the old ding-dong (choose "Ding-dong" to keep it); the red "late" mark follows the **15-minute** company default instead of the old fixed 10 (amber at half).

**Left over from Step 7:**
- No "Test sound" button in Settings; sounds are untested on real devices (volume, Android/iOS/Windows).
- "Seen" means: tap the ticket header, tap or act on any item, or press its buttons. There is no separate "open ticket" view.
- A line removed completely appears on the cancel slip only in the reason text (see §7a).
- The kitchen still reads the whole KOT; per-printer split slips come with Step 8.

### Step 6 details (what was built)
| File | Change |
|---|---|
| `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md` | **Step 6 SQL** in §11: `menu_session`, `item_menu_session` (item **group** ↔ timing), `bill_item.menu_session_id` + `out_of_time` |
| `lib/models/menu_timing.dart` | New, pure and tested: `MenuSession` (crosses midnight, day mask, after-midnight belongs to the start day), `MenuTimingData` (`activeAt`, `isOutOfTime`, `visibleInGrid`, `stampFor`), validation, overlap warning |
| `lib/core/backend/*`, `rest/rest_backend.dart`, `services/supabase_service.dart` | `getMenuSessions`, `saveMenuSession`, `getItemMenuSessions`, `setItemMenuSessions` |
| `lib/core/services/supabase_service.dart` | **Stamping in the service:** `createBill` and `saveOrderWithKot` add `menu_session_id` + `out_of_time` to every sold line using the real clock, so ALL POS screens are covered. Does nothing when no timing is configured; a failed lookup never blocks a sale; if the columns are missing it saves without them and raises the schema banner (`_insertBillItems`). Timings cached for 1 minute |
| `lib/features/admin/presentation/menu_timing_screen.dart`, `lib/home_shell.dart` | New **Menu Timings** screen (24-hour bar, list, add/edit dialog with time pickers, days, colour, overlap warning, "add Morning/Afternoon/Night" shortcut), menu entry under Admin Masters |
| `lib/features/admin/presentation/item_master_screen.dart` | "Available: All day / Morning / Afternoon / Night" on the Item Group form (only shown once a timing exists); saves via `setItemMenuSessions` |
| `lib/providers/providers.dart` | `menuTimingProvider`, `menuTimingPickProvider` (manual menu switch), `menuClockProvider` (30 s tick) |
| `lib/features/pos/widgets/menu_timing_chip.dart` | `MenuTimingChip` ("Morning menu · till 11:30 am ▾", tap to switch), `MenuTimingView`, `OutOfTimeMark` (greyed + clock, still tappable) |
| `lib/features/pos/presentation/modern_pos_screen.dart`, `lib/features/orders/order_composer_screen.dart` | Chip; grid lists only the running timing's groups + all-day groups; **search shows everything** (in the main POS, searching looks across all groups); out-of-time tiles greyed |
| `test/menu_timing_test.dart`, `test/menu_timing_widgets_test.dart` | 30 tests (midnight crossing, day mask, all-day, hidden timings, stamp, chip, manual switch, mark) |

**Rules as built:** no timing on a group = all day. Price never changes. The out-of-time flag always uses the real clock; a manual menu switch only changes what the grid lists. With no timings configured nothing changes anywhere (no chip, no filter, nothing stamped).

**Left over from Step 6:**
- The cart/ticket does not yet show "🕐 out of time" next to a line (the preview did); the flag is saved on the bill line though.
- No bulk "Assign items…" / "tick a whole category" — timings are set per item group on its form.
- Classic POS and Quick Bill screens have no chip/filter (their sales are still stamped correctly).
- The "items sold outside their timing" report is not built (data is recorded; user hasn't decided).
- REST endpoints (`/menu-sessions`, `/item-menu-sessions`) have no server behind them.

### Step 5 details (what was built)
| File | Change |
|---|---|
| `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md` | Added **Step 5 — Counter flow, covers & billing** SQL to §11 (`bill_cover` table + indexes, `kot_master.{kind,cancel_reason,seen_at}`, `bill_master.{table_id,table_name,pax,cover_count,discount_value,net_sales,print_count,settlement_no,is_printed,printed_at}`) |
| `lib/models/counter_billing.dart`, `lib/models/models.dart` | New `counter_billing.dart` (`CoverLine`, `CoverSummary`, `BillSplitMode`, `DiscountKind`, `ComputedBillGroup`, `computeBillGroups` for combined vs separate bills, `%` & proportional `₹` discount sharing, Regular/Composition/No GST, `Nearest ₹1` round-off, `quickCashSuggestions`, `diffSentLines`); added `CafeTable.hasPrintedBill` |
| `lib/core/services/supabase_service.dart`, `lib/core/backend/{pos_backend,backend,supabase_backend}.dart`, `rest/rest_backend.dart` | Added `getSessionBills`, `updateCoverPax`, `saveSentItemEdits` (updates/deletes `bill_item`, recomputes `bill_master` & clears `is_printed`, creates Cancel KOT with `kind = 'cancel'`), `settleOrPreBillCovers` (Print bill only vs Settle & Print, combined `settlement_no` + `bill_cover`, `net_sales`, `pax`, `cover_count`), and `reprintBill`; updated `getTables` (`has_printed_bill`), `getDetailedItemsForSession` (`bill_item_id`, `gst_rate`, `hsn_code`), and `saveOrderWithKot` (`pax`, `table_name`, resets `is_printed`); missing-column/table retry fallbacks throughout |
| `lib/features/orders/widgets/{cancel_reason_dialog,counter_bill_dialog}.dart` | New `CancelReasonDialog` (cancelled item summary, 1-tap numbered preset reasons from `settings.cancelReasons`, keys `1`–`9`, `Esc`) and `CounterBillDialog` (responsive 80mm receipt preview, combined vs separate split toggle, cover checklist, `%`/`₹` preset & custom discount + manager limit check, Cash change calculator + UPI ID, `Print bill only` vs `Settle & Print`, thermal PDF helper `printCounterBillsPdf`, keys `C`/`U`/`K`/`Enter`/`Esc`) |
| `lib/features/orders/{tables_screen,order_composer_screen}.dart`, `widgets/{tables_floor,table_panel,cart_pane}.dart` | Counter flow when `waiter_mode = main_system`: `Table no.` jump field (`/` shortcut), yellow `"Bill printed"` tile state, free table straight to menu Cover 1, Guests (`pax`) stepper, `Edit sent` + Cancel KOT flow, `Ctrl+Enter` send KOT, `TablePanel` `✎ Edit` on open covers & `Reprint` on paid covers, `paidTableVisibleMinutes` setting (`own_device` flow untouched) |
| `test/counter_billing_test.dart` | 12 unit + widget tests (`computeBillGroups` combined/separate/GST/round-off, `diffSentLines`, `TablesFloor` jump & yellow printed badge, `TablePanel` Edit/Reprint, `CartPane` pax & sent edit steppers, `CancelReasonDialog` digit shortcut, `CounterBillDialog` desktop + 390px narrow phone flows & discount limit) |

**Left over from Step 5:**
- The new REST API endpoints (`/sessions/:id/bills`, `/covers/:id/pax`, `/covers/:id/sent-edits`, `/sessions/:id/counter-bill`, `/bills/:id/reprint`) have no MySQL/REST server behind them yet (Step 10).

---

## 6. Decisions (final — don't re-ask)

**Waiters**
- Mode per restaurant: `own_device` (today's flow, default, unchanged) or `main_system` (one counter PC).
- Main system: all tables shown with waiter names; allocation is permanent until changed; unallocated = "No waiter"; changing waiter moves the running order too.

**Counter flow & billing**
- Free table → menu as Cover 1; busy table → cover panel. Pax optional (default 1).
- Reducing sent items needs a reason → kitchen CANCEL slip.
- Bill one cover, or tick covers → one combined bill or separate bills.
- "Print bill only" vs "Settle & Print". Discount None/5/10/15 + custom (% or ₹). Cash/UPI/Card, no split payment.

**Reports**
- Sales = after discount, before GST. Waiter taken from the bill. Date presets, drill-down, Print A4 (A5 option), Excel, day-by-day trend.

**Item timings**
- No timing = all day. POS grid hides out-of-time items; search shows them greyed and **still addable** (never blocked, no permission). Record `menu_session_id` + `out_of_time`. Same price all day.

**Numbering**
- Bill: admin chooses **Common** (default, `CAFE/2026-27/000124`) or **Device-wise** (`CAFE/P1/2026-27/000124`). Financial year from 1 April. Always starts at 1.
- Local + Common: a device that can't reach the server uses its device series until reconnected.
- KOT: configurable like the bill (prefix, digits, separator, common/device-wise, reset daily/FY/never).

**Printing & tax**
- LAN, USB, Bluetooth and system dialog. KOT to one printer, or routed by category.
- GST type: Regular / Composition / No GST. FSSAI and UPI QR on bills.

**Local mode**
- No backend server; `mysql_client` direct. Only our app writes to MySQL; one MySQL per restaurant.
- Asked at first launch: Cloud or Local. Offline up to a full day. Master edits need the server. Our team installs. No Supabase→local migration.

**Database**
- Local schema is redesigned (category → item → item_variant, price only on variant; order lines separate from bills; `bill_cover`).
- Supabase: additions only. New tables follow the live pattern (**no JWT RLS** — the app uses the anon key with its own user table, so JWT policies would block it). Securing all tables is a separate future job.

---

## 7. Open items and doc gaps

| Item | Note |
|---|---|
| Schema docs are behind the settings decisions | **Done for Steps 3 & 8 tables:** `number_series`, `printer`, `printer_route`, `print_config`, and `company_settings` columns added to both schema docs |
| Older numbering text | **Done:** Schema doc §6 and Supabase doc §5 updated to match Section 6 above |
| Table names | Supabase uses `item_category` / `table_section`; local schema doc says `category` / `section` |
| Report for items sold outside timing | **Done:** "Items Sold Outside Timing" card in Bills & History → Insights + exported Sales Report PDF (reads `bill_item.out_of_time`) |
| Waiter colours | Counter preview uses an older set than the reports preview (`#257de0 #f47230 #00b894 #f2a600 #ee7fac`, no waiter grey) |
| Supabase doc §10 | `bill_master.table_id` and how old bills show in reports: not confirmed |
| Requirements doc §6 | Builder's own choices not explicitly confirmed |

---

## 7a. Code review of Steps 3–5 (2026-12-07) — fixes applied, still UNVERIFIED on a real database

Reviewed `supabase_service.dart`, the Step 3–5 SQL and `computeBillGroups`; fixes were then made. **Nothing below has been run against Supabase** (no Postgres available locally) — run the Step 3, 4, 5 SQL on a **test project first** and exercise: Print bill only, settle one cover, settle combined covers, reduce / remove / add sent items, with and without the inventory module.

| # | Finding | Status |
|---|---|---|
| 1 | `bill_master.round_off` was never created, so every settle silently dropped all new columns | **Fixed** — column added to Step 5 SQL; `discount_type` (an existing column) removed from the "optional columns" list |
| 2 | Cancel slips deducted stock again; cancelled stock never returned | **Fixed in SQL** — `deduct_stock_on_kot` skips `kind = 'cancel'`; `apply_sent_item_edits` writes `void_reversal` ledger rows for cancelled quantities |
| 3 | Editing sent items was not atomic | **Fixed** — one DB function `apply_sent_item_edits` (locks the bill, refuses if not open). Dart now builds a pure plan (`planSentItemEdits`, tested) and makes one RPC call |
| 4 | Missing SQL silently dropped data | **Fixed** — `SupabaseService.schemaWarnings` + yellow `SchemaWarningBanner` in the shell lists the dropped columns |
| 5 | Settling covers was one update per cover | **Fixed** — one DB function `apply_bill_settlement` (also aborts if a bill was already settled on another device) |
| 6 | Bill numbers taken when a cover's bill is opened; combined bill leaves other covers' numbers as paid bills | **Fixed** — open covers hold a unique draft `OPEN-...` number until first Print/Settle; combined settlement assigns ONE real `bill_number` (`settlement_no`) and gives extra combined rows `CMB-...` (`Bill.fromJson` displays `settlement_no`) |
| 7 | Step 5 SQL needs Step 3 first | **Fixed** — run order noted in the SQL doc |
| 8 | After a discounted pre-bill, adding items makes the on-screen running total wrong (settle recalculates correctly) | **Fixed** — `saveOrderWithKot` and `saveSentItemEdits` recompute pre-discount totals from `bill_item`s and clear stale pre-bill discount / `round_off` / `is_printed`; cancelling all sent lines closes the empty bill/cover cleanly |
| 9 | Numbering fell back to the old format on any error | **Fixed** — only falls back when the SQL is missing; other errors are raised |
| + | Bug found while fixing #3: lines a reduction did not touch were left out of the new bill total | **Fixed** (covered by tests) |
| + | Deleted sent line on CANCEL slip & `own_device` UI audit | **Fixed** — `kot_item` now stores `item_name_snapshot` with nullable `bill_item_id` (`ON DELETE SET NULL`), so removed items show as real rows on KDS CANCEL slips; `own_device` audited & covered by `test/own_device_flow_test.dart` (fixed `CartPane` live edit total & wide-screen Back from `✎ Edit`) |
| + | Re-running Local setup / `media` uploads / `pos_app` MySQL user | **Fixed** — `SetupFlow` reuses matching device registrations (`D1`) and can provision restricted `pos_app` user; `LocalMediaStore` + `media` table (schema v3) support item & avatar image uploads in Local mode |

**Behaviour change:** Counter billing and "Edit sent items" now REQUIRE the Step 5 SQL (they show "Database update needed" otherwise). The old flow keeps working without it.

**Not yet reviewed:** the REST backend and live Supabase DB execution (no Postgres available locally).

---

## 8. Repo state

- Step 2 and Steps 3–7 are committed on branch **`feature/local-mysql`** (`2084a70`, `5c6b91e`); Steps 8 & 10 are committed and pushed too (`3240521`, `d9f8cc1`; not merged into `main`). The 2026-12-07 fixes for simultaneous saving and for cancelling a server change are committed (`f1d8c5f`), and Step 9 (reports) is committed on this branch.
- That commit also includes the earlier login screen redesign (`login_screen.dart`, `widgets/`, preview images, `pubspec.yaml`, its test).
- Check: `flutter analyze` (only the 3 old style notes) and `flutter test` (all non-skipped tests pass; MySQL integration tests and the live-API test are skipped unless their server is configured).
- Do **not** run `dart format` on whole existing files: it rewrites a lot of old code.

---

## 9. Log

| Date | What happened |
|---|---|
| 2026-12-05 | Requirements gathered; 5 previews locked; schema, Supabase, settings and roadmap docs written |
| 2026-12-05 | Step 2 SQL added to Supabase doc; Categories & Sections coded; 44 tests pass; awaiting user's SQL run and UI check |
| 2026-12-05 | Everything committed on `feature/local-mysql` (analyze, 44 tests and web build passed) |
| 2026-12-05 | Schema docs synced; Step 3 SQL added to Supabase doc; Settings & Bill/KOT numbering coded; 57 tests pass; awaiting user check / SQL run |
| 2026-12-05 | Step 4 SQL added to Supabase doc; Waiters, colour slots, User/Table allocation & main-system Tables/KOT waiter flow coded; 66 tests pass; awaiting user check / SQL run |
| 2026-12-05 | Step 5 SQL added to Supabase doc; Counter flow, Guests/pax, edit sent items + Cancel KOT, pre-bill & combined/separate cover billing, and reprint coded; 78 tests pass; awaiting user check / SQL run |
| 2026-12-07 | Steps 3–5 reviewed; fixes: Step 5 SQL rewritten (round_off, stock trigger, 2 atomic functions), `planSentItemEdits` + RPC calls, schema warning banner; 88 tests pass; SQL not yet run |
| 2026-12-07 | Step 6 (item timings) coded: model + tests, SQL, backend, Menu Timings screen, Item Group chips, POS chip/filter, sale stamping; 118 tests pass; SQL not run |
| 2026-12-07 | Step 7 (kitchen) coded: per-device chime, sounds, cancel alert, repeat-until-seen, late-after setting, red CANCEL ticket, markKotSeen; SQL = one index; SQL not run |
| 2026-12-07 | Step 8 (printing) coded: receipt model, ESC/POS encoder, layouts, KOT routing, queue + retry, LAN/Bluetooth/installed/dialog transports, Printing screen, KOT/CANCEL/bill printing wired; 252 tests pass; SQL not run, no real printer tried |
| 2026-12-07 | Step 10 (Local MySQL, online) coded: schema, connection layer, Local backend, first-launch setup screens; tests run on a real MySQL 8; web build OK; not yet tried by hand in a running app |
| 2026-12-07 | Step 10 DB setup/connectivity/login polish: fixed Create Restaurant form reset bug & millisecond `last_login` session-kick bug, added Settings → Server & Login Change Server (PIN-gated), hid Cloud registration in Local mode, added device prefix preview/existing-devices list, wired `LocalDb.unknownColumns` banner & `LocalDbException` error mapping, added macOS network client entitlement & `SetupFlow`/login/bootstrap tests; remaining Step 10 items marked pending |
| 2026-12-07 | Fixed `LocalDb.save`/`updateWhere` pool deadlock inside `transaction()` when `poolSize == 1` (`writableColumns` & `primaryKey` now use `via`) that caused Create Restaurant to hang after Install Tables |
| 2026-12-07 | Fixed: orders/KOT numbering failed with "Deadlock found" when devices saved at the same moment; Change server erased the saved server before a new one was set up (now cancellable) |
| 2026-12-07 | Step 9 (reports) coded and committed: waiter-wise sales, table-wise covers, drill-down, print A4/A5, Excel; 322 tests pass, web build OK; not yet tried on real data |
| 2026-12-07 | Roles & user access coded (preview locked): role and per-user access, manager approval, checks on all screens; not yet tried in a running app |
| 2026-12-07 | Counter keyboard flow matched to the locked preview: search ready on open, Enter adds the first match, "t2" opens table 2, number keys pick a waiter, Enter starts a new cover; covered by `test/counter_keyboard_test.dart` |
| 2026-12-07 | Main-system Tables and order screens rebuilt to match `counter_order_flow_preview.html` (wide windows). Admin also sees the figures and All/Occupied/Available filters; other roles see only the preview. Own-device mode and phones unchanged. Keys covered by `test/counter_keys_flow_test.dart`; not yet tried by hand |
| 2026-12-07 | UI run in a browser with demo data. Found 4 issues (fixed 2026-12-08): a free table with no waiter asked to assign one; Enter did not start a new cover after Esc back to the panel; waiter box said "Keys 1–1" with one waiter; bill box not restyled |
| 2026-12-07 | Local MySQL demo seed (`assets/sql/local_demo_seed.sql`), 37 bundled menu images (`assets/images/menu/`), and `AppImage` offline asset rendering added across UI screens; covered by `test/app_image_test.dart` and `test/local/local_demo_seed_test.dart` (372 offline tests pass; 117 live/optional tests skipped) |
| 2026-12-08 | Main POS Terminal (`ModernPosScreen`) redesigned from `docs/web-view/main_pos_terminal_preview.html`: single-row `PosTopBar` + `MenuTimingSegmentedBar` (`Auto`/Morning/Afternoon/Dinner/`All`), photo/dense/text grid without item-count rebuild blink, `"No matching items"` reset state, `/` + `Enter` first-match add, top-header `Options & Print` (Auto-Print ON) & rights-gated `Discount` (disabled on Quick Bill and across POS screens without discount rights), default CGST/SGST & Cash Change helper with `Hold`/Resume + settlement footer; covered by 13 tests in `test/modern_pos_screen_test.dart` (`flutter test`: 387 passed, 117 skipped; `flutter analyze`: 0 errors/warnings) |
| 2026-12-08 | Step 11 (Offline + Sync) coded from locked Tab ② of `local_mode_setup_preview.html`: SQLite mirror (`sqflite`/`sqflite_common_ffi`), outbox queue + push/pull `SyncEngine`, `SyncedLocalBackend`, offline bcrypt login (7 days), Common→device numbering fallback, `SyncStatusPill`, `SyncScreen`, `Settings → Devices` tab, offline banners, and 4 s `TablesScreen` polling (`flutter test`: 402 passed, 117 skipped; `flutter analyze`: 0 errors/warnings) |
| 2026-12-08 | Fixed the 4 Counter UI bugs from the 2026-12-07 browser run: removed free-table waiter prompt (`tables_screen.dart`), restored `＋ New cover` focus when returning via Esc (`counter_table_panel.dart` + `tables_screen.dart`), fixed single-waiter hint to `"Key 1 picks a waiter"` (`waiter_picker_dialog.dart`), and restyled `CounterBillDialog` + paper receipt preview (`counter_bill_dialog.dart` + `counter_style.dart`) to match `counter_order_flow_preview.html` (`flutter test`: 403 passed, 117 skipped; `flutter analyze`: only the 3 old style notes) |
| 2026-12-08 | Fixed the 6 open §7a & Local mode items: (1) bill numbers now generated at Print/Settle time with one number per combined bill (`OPEN-...`/`CMB-...` drafts + `apply_bill_settlement` + `checkoutCover`/`checkoutTable`); (2) `saveOrderWithKot` & `saveSentItemEdits` recompute from `bill_item`s and clear stale pre-bill discounts, plus cancelling all lines closes the empty cover/sitting; (3) `kot_item.item_name_snapshot` + nullable `bill_item_id` (`ON DELETE SET NULL`, schema v3) keeps removed items on CANCEL slips; (4) `own_device` UI audited & tested (`test/own_device_flow_test.dart`, fixed `CartPane` live edit total & wide-screen Back from `✎ Edit`); (5) `SetupFlow` reuses saved device ID/code on re-setup (`LocalSetup.reuseDevice`); (6) Local `media` table (`LocalMediaStore` + `LocalMediaImageProvider`) + restricted `pos_app` MySQL user (`LocalSetup.provisionAppUser`). Verified: `flutter test` 408 passed, 117 skipped; `flutter analyze` 0 errors/warnings (3 old style notes) |
| 2026-12-08 | Completed all 3 feature groups: (1) Tamil / non-Latin ESC/POS `GS v 0` bitmap mode & logo printing + Layout/Printer switches (`PrintPrefs`, `receipt_rasterizer.dart`) and shaped Tamil + logo rendering across Report/Receipt PDFs (`report_pdf.dart`, `sales_report_pdf.dart`, `bill_receipt_inspector.dart`, `receipt_pdf.dart`); (2) Step 2/6 UI polish — `itemCategoriesProvider` + `orderMenuCategories` sortOrder & colour swatches in Counter/Modern/Classic POS + `BillsScreen`, inline Category/Section add/edit form (`CategorySectionMasterScreen`), `"out of time"` badge on `CartItemRow`/`CartPane`/`CounterTicket` (`OutOfTimeBadge`), and `"Items Sold Outside Timing"` report in `BillsInsightsTab` & `exportSalesReportPdf` (`outOfTimingItemsFromBills`); (3) Wired Classic POS, Quick Bill, and `TablesScreen` (`own_device` `PaymentDialog`) to `PrintCoordinator` (`printCartBillThermal` / `printCounterBillsThermal`). Verified: `flutter test` 420 passed, 117 skipped; `flutter analyze` 0 errors/warnings (2 old style notes) |
| 2026-12-08 | Added table seat capacity (`🪑`) UI across Tables & KOT (previewed in `docs/web-view/table_seats_preview.html`): `CafeTable.activePax` populated from `table_cover.pax` in Supabase, Local MySQL & SQLite `getTables`; `CounterFloor` section totals, seat dots, `🪑` seat/guest pill; `CounterTablePanel` `🪑 N seats allowed` badge & occupied count; `CounterTicket` & `CartPane` seat ratio + non-blocking over-capacity hint; `TablesFloor` & `TablePanel` `🪑` label. Covered by 6 tests in `test/table_seats_ui_test.dart` (`flutter test`: 435 passed, 117 skipped; `flutter analyze`: 0 errors/warnings, 2 old style notes) |
| 2026-12-08 | Designed **Local-first Login & Guided Onboarding** HTML preview (`login_local_setup_preview.html`, **Pending** — no Flutter code written): opens directly to Login with Cloud temporarily commented out; top Local Storage setup bar (PIN → MySQL IP/Port/User/Pass auto-discovery without asking DB name for existing clients → Error 1049 1-click Create DB & Install Tables + minimal Company/Admin for brand-new PCs → silent auto-detected `D1`/`P1` device code without manual PC/Mobile split); unlocks Login; post-login marketing-style onboarding banner prompts new empty cafes to set up Company Master → Menu Items → Tables → Staff/Printer while staying hidden for existing restaurants. Logged as pending in `docs/PROGRESS.md` for later implementation |
| 2026-12-10 | Updated `login_local_setup_preview.html` and `docs/PROGRESS.md` pending plan with `information_schema` multi-database handling: ignores unrelated schemas, auto-selects when 1 RasaBhojan DB exists, shows a restaurant picker (plus `+ Create a New Database`) when multiple RasaBhojan DBs exist, and shows clickable empty-DB targets when 0-table schemas exist. Still **Pending** — no Flutter code written |
| 2026-12-10 | Added **15-second First-Login Animated Product Promo** (with **Skip**, **Pause**, **Bell Sound ON/OFF**) to `login_local_setup_preview.html` and `docs/PROGRESS.md`: highlights Fast POS & Quick Bill, Table & Cover billing with Edit Sent/Cancel KOT, interactive Quick Bill vs Table KOT demo with animated sizzling wok/pan toss + fire flames + Kitchen Monitor receipt + real bell chime sound, and Thermal Print / Timings / Reports / LAN Sync overview before entering the workspace onboarding banner. Still **Pending** — no Flutter code written |
| 2026-12-10 | Locked **15-second** (`6 × 2.5s`) Light-UI Desktop & Mobile promo in `login_local_setup_preview.html`: redesigned Scene 1 (`1. Reveal` Light Command Hub + Mobile Companion with LAN sync pulse), white-stage close-spaced `34px × 34px` architectural grid, alternating colorful left/right text explanations, `assets/sounds/ding_dong.wav` Kitchen Monitor bell, mobile responsiveness, Scene 2 `Settle & Print` click + 80mm thermal bill sliding **outside** both Desktop & Mobile, Scene 3 Table `T2` click → Order dialog popup → add items → `Send KOT ✓`, and Scene 5 Reports live growing progress bars + counting KPI numbers (design finalized) |
| 2026-12-10 | **Implemented** the Local-first setup & onboarding flow from `login_local_setup_preview.html`: (1) App opens straight to `LoginScreen` (`lib/main.dart`) with Cloud registration temporarily commented out and a top Local Storage configuration banner locking Sign In until MySQL setup completes; (2) Added `information_schema` server discovery (`LocalSetup.discoverServer`), 1-click Error-1049 database creation (`LocalSetup.createDatabaseAndInstallTables`), empty-schema installer, multi-DB restaurant picker (`LocalStorageSetupDialog`), and silent `D1`/`P1` device assignment (`LocalSetup.autoAssignDevice`); (3) Added `OnboardingStore`, 15-second Light-UI `FirstLoginPromoOverlay` (using `assets/sounds/ding_dong.wav`) shown once on fresh admin setup, and 4-step `WorkspaceOnboardingBanner` in `AuthenticatedShell` (hidden for existing restaurants with items). |
| 2026-12-11 | Setup guide restyled to match `login_local_setup_preview.html`: guide now shows on every admin screen with a green ready state until sign-out, "Skip guide" lasts for the session, sidebar setup badges and next-step buttons while guided, and an empty-menu card on POS (admin and cashier versions). Cafes with a finished setup see the usual screens. 15s promo rebuild still pending |

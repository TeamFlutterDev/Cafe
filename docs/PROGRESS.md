# RasaBhojan — Progress & Handoff

**Read this first.** It says what is done, what is next, and where everything is.
**Last updated:** 2026-12-05 (Step 2 code written)

> **Rule for anyone continuing (person or AI):** after finishing any task, update
> this file: the status table, the log at the bottom, and "Next action".

---

## 1. Next action

1. **User:** run the Step 2 SQL — `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md`, **section 11**.
2. **User:** run the app, open **Admin → Categories & Sections**, save one item group with a category and one table with a section.
3. Fix whatever is found.
4. When the user says OK → start **Step 3: Settings & bill/KOT numbering**.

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
| `waiter_allocation_preview.html` | Waiter mode, table allocation | No — Step 4 |
| `counter_order_flow_preview.html` | Find table → cover → items → KOT → bill | No — Step 5 |
| `waiter_table_reports_preview.html` | Waiter-wise sales, table-wise covers, print A4/A5 | No — Step 9 |
| `local_mode_setup_preview.html` | ① Cloud/Local setup ② sync ③ categories/sections/timings ④ item/table/user forms ⑤ POS timing chip | Only part of ③ and ④ |
| `settings_config_preview.html` | Bill/KOT numbers, printers, routing, layout, tax & others | No — Steps 3 and 8 |

Other previews in that folder (login, chime sounds, recipe editor, bills history, kitchen monitor, stock) are from earlier work and are not part of this plan.

---

## 5. Status

| Step | Work | Status |
|---|---|---|
| 0 | Branch + backup + test project | **Skipped** (user went straight to Step 1/2; branch `feature/local-mysql` created at first commit) |
| 1 | Supabase additions | **SQL written per step** in §11 of the Supabase md. Only Step 2's block exists. Nothing run yet |
| 2 | Categories & Sections | **Code written**, analyzer + tests pass. **Not run against the database, not seen in a running app, not user-approved** |
| 3 | Settings & bill/KOT numbering | Not started |
| 4 | Waiters & allocation | Not started |
| 5 | Counter flow, covers & billing | Not started |
| 6 | Item timings | Not started |
| 7 | Kitchen updates (per-device chime, cancel slips) | Not started |
| 8 | Direct printing + KOT routing + layouts | Not started (today: only PDF system print dialog via `printing`) |
| 9 | New reports | Not started → Cloud release point |
| 10 | Local MySQL (online) | Not started |
| 11 | Offline + sync | Not started |
| 12 | Windows exe + installer + backup | Not started |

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
- POS screens still read the old section text; they don't use category order or colour yet.
- Add/edit is a popup (preview showed an inline form).
- The REST endpoints (`/item-categories`, `/table-sections`) have no server behind them.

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
| Schema docs are behind the settings decisions | Add `number_series`, `printer`, `printer_route` and the new settings columns to both schema docs (configuration doc §9) before Steps 3 and 8 |
| Older numbering text | Schema doc §6 and Supabase doc §5 describe the earlier fixed format. **Section 6 above wins** |
| Table names | Supabase uses `item_category` / `table_section`; local schema doc says `category` / `section` |
| Report for items sold outside timing | Asked, not answered; data is recorded anyway |
| Waiter colours | Counter preview uses an older set than the reports preview (`#257de0 #f47230 #00b894 #f2a600 #ee7fac`, no waiter grey) |
| Supabase doc §10 | `bill_master.table_id` and how old bills show in reports: not confirmed |
| Requirements doc §6 | Builder's own choices not explicitly confirmed |

---

## 8. Repo state

- Work is committed on branch **`feature/local-mysql`** (not pushed, not merged into `main`). Continue on this branch.
- That commit also includes the earlier login screen redesign (`login_screen.dart`, `widgets/`, preview images, `pubspec.yaml`, its test).
- Check: `flutter analyze` (3 old style notes) and `flutter test` (44 pass).
- Do **not** run `dart format` on whole existing files: it rewrites a lot of old code.

---

## 9. Log

| Date | What happened |
|---|---|
| 2026-12-05 | Requirements gathered; 5 previews locked; schema, Supabase, settings and roadmap docs written |
| 2026-12-05 | Step 2 SQL added to Supabase doc; Categories & Sections coded; 44 tests pass; awaiting user's SQL run and UI check |
| 2026-12-05 | Everything committed on `feature/local-mysql` (analyze, 44 tests and web build passed) |

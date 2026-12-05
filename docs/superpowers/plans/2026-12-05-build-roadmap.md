# Build Roadmap — Waiter, Covers, Settings, Printing, Reports, Local MySQL

**Date:** 2026-12-05
**Status:** Roadmap for approval. No code yet. Each phase gets its own detailed task plan just before it starts.
**Approach:** one feature at a time, end to end (data → screen → test → user check). Cloud (Supabase) first, Local MySQL after.

**Source documents**
- Requirements: `docs/superpowers/specs/2026-12-05-local-mysql-offline-sync-design.md`
- Local schema: `docs/superpowers/specs/2026-12-05-local-mysql-schema-design.md`
- Supabase additions: `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md`
- Settings: `docs/superpowers/specs/2026-12-05-configuration-design.md`
- Locked UIs: `docs/web-view/` (waiter_allocation, counter_order_flow, waiter_table_reports, local_mode_setup, settings_config)

## Rules for every phase
1. Work on branch `feature/local-mysql` (never on `main`).
2. Supabase changes are **additions only**; SQL is run on a test project first, then the real one, with a backup before.
3. Each phase ends with: tests pass, `flutter analyze` clean, **old flow regression check** (login → order → KOT → bill → print → reports on Supabase), and the user tries it in the app.
4. Nothing moves to the next phase until the user says OK.

---

## Phase 0 — Safety (½ day)
1. Commit current work (previews, docs, login changes) on a new branch `feature/local-mysql`.
2. Full backup of the Supabase database.
3. Create a Supabase **test project** with the same schema for trying migrations.
4. Write the **regression checklist** (today's full flow) and run it once as the baseline.

**Done when:** branch exists, backup saved, baseline checklist passes.

## Phase 1 — Supabase additions + backfill (1–2 days)
1. SQL migration file: 6 new tables + new columns (per the additive-changes doc), RLS, indexes.
2. Backfill script: categories, sections, default company settings, bill report fields, waiter colours.
3. Run on the test project → run regression checklist on the **old app** → run on the real project.

**Done when:** old app works unchanged on the new database.

## Phase 2 — Categories & Sections (1–2 days)
1. Backend methods: list / save categories and sections (`PosBackend` + `SupabaseBackend`).
2. Admin screens: Categories, Sections (locked preview ③).
3. Item Group form: Category picker. Table form: Section picker. Old text fields still written.
4. POS category tabs read from categories.

**Done when:** items and tables use the lists; old data appears in the right places.

## Phase 3 — Settings & numbering (2–3 days)
1. `company_settings` read/write + Settings screen tabs ① and ⑤ (locked preview).
2. Bill numbering: Common / Device-wise, prefix, digits, separator, FY, takeaway series, start 1.
3. KOT numbering: same options + reset daily / FY / never.
4. Tests for number formatting and FY rollover (31 Mar → 1 Apr).

**Done when:** new bills and KOTs follow the settings; old numbers untouched.

## Phase 4 — Waiters & allocation (2 days)
1. User form: Is waiter, colour slot, new permissions.
2. Table form: allocated waiter. Waiter mode setting (own device / main system).
3. Tables screen: waiter chips, waiter name on tables, change/assign waiter (permanent).

**Done when:** main-system mode shows allocations; own-device mode is exactly as before.

## Phase 5 — Counter flow, covers & billing (4–6 days, largest)
1. Counter flow per locked preview: type table + Enter, free table → menu, busy table → cover panel.
2. Edit sent items: reduce with reason → CANCEL KOT (`kind = cancel`).
3. Bill dialog: covers checklist, one combined vs separate bills (`bill_cover`, `settlement_no`), discount presets / custom % or ₹, Cash / UPI / Card, Print bill only vs Settle & Print.
4. Save waiter, pax, cover_count, net_sales, business_date on bills.
5. Keyboard shortcuts.
6. Tests: bill totals, discount sharing, combined bill, cancel KOT.

**Done when:** the full counter flow works and the old POS flow still works.

## Phase 6 — Item timings (1–2 days)
1. Menu Timings screen; Item Group "Available" chips.
2. POS: timing chip, grid filter, search shows out-of-time items greyed but addable.
3. Save `menu_session_id` + `out_of_time` on bill items.

**Done when:** menu changes by clock; out-of-time sales are recorded.

## Phase 7 — Kitchen updates (1 day)
1. Chime on/off + sound saved per device; CANCEL alert sound.
2. CANCEL slips shown in red; late KOT marking.

## Phase 8 — Printing (4–5 days)
1. Printer list + connection types: LAN/Wi-Fi, USB (Windows), Bluetooth (Android), system dialog.
2. Test print; printer offline → keep and retry with banner.
3. KOT routing: one printer or by category; split slips "1 of 2".
4. Bill and KOT layouts per settings: GST type Regular / Composition / No GST, FSSAI, UPI QR, DUPLICATE, NOT PAID, CANCEL slip.
5. Test on real printers (80 mm and 58 mm).

**Done when:** KOTs and bills print directly on real printers in all connection types.

## Phase 9 — Reports (2–3 days)
1. Waiter-wise sales, table-wise covers, day-by-day trend, drill-down, Print A4/A5, Excel (locked preview).
2. Check totals against the Bills screen for the same dates.

**Cloud release point:** after Phase 9 the Cloud version has every new feature. Can be shipped to clients here.

---

## Phase 10 — Local MySQL foundation (3–4 days)
1. MySQL schema SQL from the local schema doc; `schema_version`.
2. Connection layer with `mysql_client`; `LocalMySqlBackend` implementing `PosBackend`.
3. First launch: Cloud / Local choice, admin PIN, server details + Test connection, device registration.
4. Works **online only** at this step (direct to MySQL).

**Done when:** the same app runs against local MySQL with all features, while online.

## Phase 11 — Offline + sync (5–7 days, hardest)
1. sqflite (phones) / sqflite_common_ffi (Windows) mirror tables.
2. Save locally first → outbox → push in one transaction; pull by `updated_at`.
3. Device-wise numbers offline; Common mode fallback to device series.
4. Sync badge, sync screen, failed items + retry, devices list.
5. Offline login (7 days), purge synced data after 7 days.
6. Tests: phone offline for a whole day, two phones editing the same table, Wi-Fi drop mid-sync.

**Done when:** a phone can work a full day offline and sync with no lost or duplicate bills.

## Phase 12 — Windows exe & installation (2–3 days)
1. Windows desktop build; USB printing check.
2. Daily backup (time, folder, keep 30 days) + restore.
3. Installer (Inno Setup) + MySQL install / firewall / fixed IP guide for our team.
4. Full test at a test restaurant setup: 1 PC + 2 phones + 2 printers.

---

## Rough total
| Part | Time |
|---|---|
| Phases 0–9 (Cloud, all new features) | ~4–5 weeks |
| Phases 10–12 (Local MySQL + offline + Windows) | ~2–3 weeks |

Estimates are for planning only; each phase plan will refine them.

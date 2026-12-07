-- RasaBhojan Demo Restaurant Seed Data (MySQL 8.0+ / 9.x Local Mode)
-- Run AFTER assets/sql/local_schema.sql.
-- Safe to re-run (uses INSERT IGNORE / idempotent UPDATEs).
--
-- Creates a complete demo restaurant: "RasaBhojan Demo Cafe" (code: DEMO)
--   * 5 users (Admin, Manager, Cashier, 2 Waiters) + Roles & Access overrides
--   * 10 tables across 4 sections with waiter allocation
--   * 3 menu timings (Morning, Afternoon, Dinner) + All-Day items
--   * 10 item groups & 27 item variants with local bundled food images
--   * Live open tables (including printed pre-bill & multi-cover), active & cancel KOTs
--   * Settled dine-in, combined-cover, takeaway & cancelled bills (today + last 6 days)
--   * Printers, category KOT routes, raw materials, variant recipes & stock ledger
--
-- Demo Login Credentials:
--   Admin   : admin   / Admin@123
--   Manager : manager / Manager@123
--   Cashier : cashier / Cashier@123
--   Waiter 1: ravi    / Waiter@123
--   Waiter 2: priya   / Waiter@123
--   Setup PIN (debug): 1234
SET NAMES utf8mb4;

-- ─── 1. Company, HSN Tax Slabs, Settings, Devices ─────────────────────────────

INSERT IGNORE INTO company_master (
  id, company_code, company_name, address, city, state, country,
  phone, email, has_gst, gstin, pan_number,
  has_table_management, has_item_variants, currency_code, timezone,
  logo_url, is_active, is_verified, show_item_images
) VALUES (
  '11111111-1111-4111-8111-111111111101',
  'DEMO',
  'RasaBhojan Demo Cafe',
  '42 MG Road, Indiranagar',
  'Bengaluru Urban',
  'Karnataka',
  'India',
  '9876543210',
  'hello@rasabhojan.demo',
  1,
  '29AABCR1234F1Z5',
  'AABCR1234F',
  1,
  1,
  'INR',
  'Asia/Kolkata',
  'assets/rasabhojan.png',
  1,
  1,
  1
);

INSERT IGNORE INTO company_hsn (
  id, company_id, hsn_code, description, gst_rate, cgst_rate, sgst_rate, igst_rate, is_active
) VALUES
  ('11111111-1111-4111-8111-111111111201', '11111111-1111-4111-8111-111111111101', '996331', 'Restaurant Food Service (5% GST)', 5.00, 2.50, 2.50, 0.00, 1),
  ('11111111-1111-4111-8111-111111111202', '11111111-1111-4111-8111-111111111101', '996332', 'Cafe Hot Beverages & Bakery (5% GST)', 5.00, 2.50, 2.50, 0.00, 1),
  ('11111111-1111-4111-8111-111111111203', '11111111-1111-4111-8111-111111111101', '210690', 'Specialty Cold Beverages (18% GST)', 18.00, 9.00, 9.00, 0.00, 1);

INSERT IGNORE INTO company_settings (
  id, company_id,
  bill_number_mode, bill_prefix, bill_digits, bill_separator, bill_include_fy,
  takeaway_separate_series, takeaway_prefix,
  kot_number_mode, kot_prefix, kot_digits, kot_separator, kot_reset,
  waiter_mode, ask_pax, discount_presets, allow_custom_discount, max_discount_percent,
  cancel_reasons, paid_table_visible_minutes, item_timings_enabled,
  gst_type, prices_include_gst, round_off, service_charge_percent, packing_charge, fssai_no,
  payment_modes, default_payment_mode, upi_id,
  kot_late_minutes, business_day_cutoff, timezone, report_paper,
  auto_lock_minutes, manager_approval, offline_login_days
) VALUES (
  '11111111-1111-4111-8111-111111111301',
  '11111111-1111-4111-8111-111111111101',
  'common', 'DEMO', 6, '/', 1,
  1, 'TA',
  'common', 'K', 4, '-', 'daily',
  'main_system', 1, '[5, 10, 15]', 1, 15.00,
  '["Customer cancelled", "Wrong item", "Not available", "Quality complaint"]',
  3, 1,
  'regular', 0, 'nearest_1', 0.00, 15.00, '11223344556677',
  '["cash", "upi", "card"]', 'cash', 'rasabhojan@okicici',
  15, '04:00:00', 'Asia/Kolkata', 'A4',
  15, '{"discount_over_max": true, "cancel_after_print": true, "reprint": true}', 7
);

-- Pre-register one waiter handheld (P1) so the Counter PC gets D1 during setup
INSERT IGNORE INTO devices (
  id, company_id, name, platform, device_code, app_version, last_seen_at
) VALUES (
  '11111111-1111-4111-8111-111111111401',
  '11111111-1111-4111-8111-111111111101',
  'Waiter Handset 1',
  'android',
  'P1',
  '1.0.0',
  DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 5 MINUTE)
);

-- ─── 2. Printers & KOT Routing ────────────────────────────────────────────────

INSERT IGNORE INTO printer (
  id, company_id, name, connection, address, port, paper, cut_paper, open_drawer, beep, is_active, sort_order
) VALUES
  ('11111111-1111-4111-8111-111111111501', '11111111-1111-4111-8111-111111111101', 'Main Kitchen Printer', 'lan', '192.168.1.50', 9100, '80', 1, 0, 1, 1, 1),
  ('11111111-1111-4111-8111-111111111502', '11111111-1111-4111-8111-111111111101', 'Counter Bill Printer', 'lan', '192.168.1.51', 9100, '80', 1, 1, 0, 1, 2),
  ('11111111-1111-4111-8111-111111111503', '11111111-1111-4111-8111-111111111101', 'Beverage Bar Printer', 'lan', '192.168.1.52', 9100, '58', 1, 0, 1, 1, 3);

INSERT IGNORE INTO company_print_config (
  id, company_id, print_gstin, print_hsn, print_qr_code, footer_text,
  copies_bill, copies_kot, auto_print_kot, auto_print_bill,
  show_fssai, show_table, show_waiter, show_pax, show_tax_breakup,
  kot_big_table, kot_show_waiter, kot_notes_bold, kot_use_kitchen_name,
  print_cancel_slip, mark_duplicate_reprint, kot_route_mode, default_kot_printer_id
) VALUES (
  '11111111-1111-4111-8111-111111111551',
  '11111111-1111-4111-8111-111111111101',
  1, 1, 1,
  'Thank you for dining at RasaBhojan Demo Cafe! Visit again.',
  1, 1, 1, 0,
  1, 1, 1, 1, 1,
  1, 1, 1, 1,
  1, 1, 'category', '11111111-1111-4111-8111-111111111501'
);

INSERT IGNORE INTO printer_route (company_id, category_key, printer_id) VALUES
  ('11111111-1111-4111-8111-111111111101', 'south indian', '11111111-1111-4111-8111-111111111501'),
  ('11111111-1111-4111-8111-111111111101', 'breakfast & bakery', '11111111-1111-4111-8111-111111111503'),
  ('11111111-1111-4111-8111-111111111101', 'lunch & biryani', '11111111-1111-4111-8111-111111111501'),
  ('11111111-1111-4111-8111-111111111101', 'chinese & starters', '11111111-1111-4111-8111-111111111501'),
  ('11111111-1111-4111-8111-111111111101', 'tandoor & curries', '11111111-1111-4111-8111-111111111501'),
  ('11111111-1111-4111-8111-111111111101', 'beverages & desserts', '11111111-1111-4111-8111-111111111503');

-- ─── 3. Five Users, Permissions, Preferences & Roles/Access ───────────────────

INSERT IGNORE INTO user_profiles (
  id, company_id, employee_code, user_name, username, password_hash,
  user_role, mob_number, user_email, user_active, is_login,
  date_of_join, is_waiter, color_slot, sort_order
) VALUES
  ('22222222-2222-4222-8222-222222222001', '11111111-1111-4111-8111-111111111101', 'EMP01', 'Arjun Mehta',  'admin',   '$2b$10$Y6nyqPmxv1tHkIW8yEhusO3fuaGWb16ISiKb1Iu.Qockhn/zSduoG', 'admin',   '9876500001', 'admin@rasabhojan.demo',   1, 0, '2026-01-10', 0, NULL, 1),
  ('22222222-2222-4222-8222-222222222002', '11111111-1111-4111-8111-111111111101', 'EMP02', 'Kavya Nair',   'manager', '$2b$10$nGz8FbkcORE.ZZtVpobl/e4FR06gb/dAS5rKc5cS9CviZGvYLtv9m', 'manager', '9876500002', 'manager@rasabhojan.demo', 1, 0, '2026-01-15', 0, NULL, 2),
  ('22222222-2222-4222-8222-222222222003', '11111111-1111-4111-8111-111111111101', 'EMP03', 'Rohan Verma',  'cashier', '$2b$10$P5.Eje0MqTZeS5KfmayYc.x2y4WT4aeshqPFZqwC29lVpBWPTJ0DG', 'cashier', '9876500003', 'cashier@rasabhojan.demo', 1, 0, '2026-02-01', 0, NULL, 3),
  ('22222222-2222-4222-8222-222222222004', '11111111-1111-4111-8111-111111111101', 'EMP04', 'Ravi Kumar',   'ravi',    '$2b$10$IF5krZouiCK4O5JpQ76So.Ft3ggw5jJipZ20QDYu0obb3vfZvSl/6', 'waiter',  '9876500004', 'ravi@rasabhojan.demo',    1, 0, '2026-02-10', 1, 1,    1),
  ('22222222-2222-4222-8222-222222222005', '11111111-1111-4111-8111-111111111101', 'EMP05', 'Priya Sharma', 'priya',   '$2b$10$sYQ0eO7lDae4zC5/j.gYPOBbGsa72omhcN37ioN3wL18F3VfGmqXS', 'waiter',  '9876500005', 'priya@rasabhojan.demo',   1, 0, '2026-02-12', 1, 2,    2);

INSERT IGNORE INTO user_permission (
  id, user_id, can_view_dashboard, can_create_bill, can_edit_bill, can_cancel_bill,
  can_apply_discount, can_manage_items, can_manage_tables, can_view_reports,
  can_manage_users, can_manage_settings, can_void_items, can_manage_stock,
  can_change_waiter, can_give_discount, can_cancel_items, can_reprint
) VALUES
  ('22222222-2222-4222-8222-222222223001', '22222222-2222-4222-8222-222222222001', 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1),
  ('22222222-2222-4222-8222-222222223002', '22222222-2222-4222-8222-222222222002', 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1, 1),
  ('22222222-2222-4222-8222-222222223003', '22222222-2222-4222-8222-222222222003', 0, 1, 0, 0, 1, 0, 1, 1, 0, 0, 0, 0, 1, 1, 0, 1),
  ('22222222-2222-4222-8222-222222223004', '22222222-2222-4222-8222-222222222004', 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0),
  ('22222222-2222-4222-8222-222222223005', '22222222-2222-4222-8222-222222222005', 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 1);

INSERT IGNORE INTO user_preference (
  id, user_id, ui_theme_type, primary_color, accent_color, font_size, layout_mode, dark_mode
) VALUES
  ('22222222-2222-4222-8222-222222224001', '22222222-2222-4222-8222-222222222001', 'MODERN', '#EA580C', '#2563EB', 'medium', 'compact', 0),
  ('22222222-2222-4222-8222-222222224002', '22222222-2222-4222-8222-222222222002', 'MODERN', '#EA580C', '#2563EB', 'medium', 'compact', 0),
  ('22222222-2222-4222-8222-222222224003', '22222222-2222-4222-8222-222222222003', 'QUICK_BILL', '#EA580C', '#2563EB', 'medium', 'compact', 0),
  ('22222222-2222-4222-8222-222222224004', '22222222-2222-4222-8222-222222222004', 'MODERN', '#EA580C', '#2563EB', 'medium', 'compact', 0),
  ('22222222-2222-4222-8222-222222224005', '22222222-2222-4222-8222-222222222005', 'MODERN', '#EA580C', '#2563EB', 'medium', 'compact', 0);

INSERT IGNORE INTO access_role (
  company_id, role_key, role_name, note, base_role, permissions
) VALUES (
  '11111111-1111-4111-8111-111111111101',
  'floor_captain',
  'Floor Captain',
  'Senior waiter who can settle tables and view Kitchen Monitor',
  'waiter',
  '{"tab.view": "allow", "tab.kot": "allow", "tab.cover": "allow", "tab.waiter": "allow", "tab.prebill": "allow", "tab.settle": "allow", "tab.cancelItem": "ask", "kit.view": "allow"}'
);

INSERT IGNORE INTO user_access (user_id, role_key, overrides) VALUES
  ('22222222-2222-4222-8222-222222222003', NULL, '{"rep.export": "allow"}'),
  ('22222222-2222-4222-8222-222222222005', 'floor_captain', '{}');

-- ─── 4. Table Sections & 10 Tables ────────────────────────────────────────────

INSERT IGNORE INTO table_section (id, company_id, name, sort_order, is_active) VALUES
  ('33333333-3333-4333-8333-333333330001', '11111111-1111-4111-8111-111111111101', 'Main Hall',    1, 1),
  ('33333333-3333-4333-8333-333333330002', '11111111-1111-4111-8111-111111111101', 'AC Lounge',    2, 1),
  ('33333333-3333-4333-8333-333333330003', '11111111-1111-4111-8111-111111111101', 'Garden Patio', 3, 1),
  ('33333333-3333-4333-8333-333333330004', '11111111-1111-4111-8111-111111111101', 'Rooftop',      4, 1);

INSERT IGNORE INTO table_master (
  id, company_id, table_number, section, section_id, allocated_waiter_id, sort_order, seating_capacity, is_active
) VALUES
  ('33333333-3333-4333-8333-333333331001', '11111111-1111-4111-8111-111111111101', 'T1',  'Main Hall',    '33333333-3333-4333-8333-333333330001', '22222222-2222-4222-8222-222222222004', 1,  4, 1),
  ('33333333-3333-4333-8333-333333331002', '11111111-1111-4111-8111-111111111101', 'T2',  'Main Hall',    '33333333-3333-4333-8333-333333330001', '22222222-2222-4222-8222-222222222004', 2,  4, 1),
  ('33333333-3333-4333-8333-333333331003', '11111111-1111-4111-8111-111111111101', 'T3',  'Main Hall',    '33333333-3333-4333-8333-333333330001', '22222222-2222-4222-8222-222222222005', 3,  2, 1),
  ('33333333-3333-4333-8333-333333331004', '11111111-1111-4111-8111-111111111101', 'T4',  'AC Lounge',    '33333333-3333-4333-8333-333333330002', '22222222-2222-4222-8222-222222222005', 4,  4, 1),
  ('33333333-3333-4333-8333-333333331005', '11111111-1111-4111-8111-111111111101', 'T5',  'AC Lounge',    '33333333-3333-4333-8333-333333330002', '22222222-2222-4222-8222-222222222004', 5,  6, 1),
  ('33333333-3333-4333-8333-333333331006', '11111111-1111-4111-8111-111111111101', 'T6',  'AC Lounge',    '33333333-3333-4333-8333-333333330002', '22222222-2222-4222-8222-222222222005', 6,  4, 1),
  ('33333333-3333-4333-8333-333333331007', '11111111-1111-4111-8111-111111111101', 'T7',  'Garden Patio', '33333333-3333-4333-8333-333333330003', '22222222-2222-4222-8222-222222222004', 7,  4, 1),
  ('33333333-3333-4333-8333-333333331008', '11111111-1111-4111-8111-111111111101', 'T8',  'Garden Patio', '33333333-3333-4333-8333-333333330003', '22222222-2222-4222-8222-222222222005', 8,  6, 1),
  ('33333333-3333-4333-8333-333333331009', '11111111-1111-4111-8111-111111111101', 'T9',  'Rooftop',      '33333333-3333-4333-8333-333333330004', NULL,                                   9,  4, 1),
  ('33333333-3333-4333-8333-333333331010', '11111111-1111-4111-8111-111111111101', 'T10', 'Rooftop',      '33333333-3333-4333-8333-333333330004', NULL,                                   10, 8, 1);

-- ─── 5. Menu Timings (Morning, Afternoon, Dinner) & Item Categories ───────────

INSERT IGNORE INTO menu_session (
  id, company_id, name, start_time, end_time, days_mask, color, sort_order, is_active
) VALUES
  ('44444444-4444-4444-8444-444444440001', '11111111-1111-4111-8111-111111111101', 'Morning',   '07:00:00', '11:30:00', 127, '#D97706', 1, 1),
  ('44444444-4444-4444-8444-444444440002', '11111111-1111-4111-8111-111111111101', 'Afternoon', '12:00:00', '16:00:00', 127, '#0D9488', 2, 1),
  ('44444444-4444-4444-8444-444444440003', '11111111-1111-4111-8111-111111111101', 'Dinner',    '18:30:00', '23:30:00', 127, '#4338CA', 3, 1);

INSERT IGNORE INTO item_category (id, company_id, name, color, sort_order, is_active) VALUES
  ('44444444-4444-4444-8444-444444441001', '11111111-1111-4111-8111-111111111101', 'South Indian',         '#D97706', 1, 1),
  ('44444444-4444-4444-8444-444444441002', '11111111-1111-4111-8111-111111111101', 'Breakfast & Bakery',   '#DB2777', 2, 1),
  ('44444444-4444-4444-8444-444444441003', '11111111-1111-4111-8111-111111111101', 'Lunch & Biryani',      '#0D9488', 3, 1),
  ('44444444-4444-4444-8444-444444441004', '11111111-1111-4111-8111-111111111101', 'Chinese & Starters',   '#EA580C', 4, 1),
  ('44444444-4444-4444-8444-444444441005', '11111111-1111-4111-8111-111111111101', 'Tandoor & Curries',    '#4338CA', 5, 1),
  ('44444444-4444-4444-8444-444444441006', '11111111-1111-4111-8111-111111111101', 'Beverages & Desserts', '#7C3AED', 6, 1);

-- ─── 6. Item Groups (10) & Item Variants (27) With Images ─────────────────────

INSERT IGNORE INTO item_master (
  id, company_id, category_id, hsn_id, item_code, item_name, description,
  unit_of_measure, base_rate, has_variants, is_taxable, is_active, image_url,
  display_order, section_label, color_tag, food_type, short_name, kitchen_name, preparation_time
) VALUES
  ('55555555-5555-4555-8555-555555550001', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441001', '11111111-1111-4111-8111-111111111201', 'ITM-001', 'Dosa', 'Crispy fermented rice & lentil crepes served with sambar & chutneys', 'PLATE', 70.00, 1, 1, 1, 'assets/images/menu/group_dosa.jpg', 1, 'South Indian', '#D97706', 'veg', 'Dosa', 'Dosa Tawa', 8),
  ('55555555-5555-4555-8555-555555550002', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441001', '11111111-1111-4111-8111-111111111201', 'ITM-002', 'Idli & Vada', 'Steamed soft idlis and crispy medu vadas with sambar & chutney', 'PLATE', 50.00, 1, 1, 1, 'assets/images/menu/group_idli_vada.jpg', 2, 'South Indian', '#D97706', 'veg', 'Idli/Vada', 'Tiffin Counter', 6),
  ('55555555-5555-4555-8555-555555550003', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441002', '11111111-1111-4111-8111-111111111202', 'ITM-003', 'Morning Toast & Eggs', 'Fresh bakes, sourdough toasts, and breakfast omelettes', 'PLATE', 120.00, 1, 1, 1, 'assets/images/menu/group_breakfast_bakery.jpg', 3, 'Breakfast & Bakery', '#DB2777', 'veg', 'Breakfast', 'Bakery & Griddle', 10),
  ('55555555-5555-4555-8555-555555550004', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441003', '11111111-1111-4111-8111-111111111201', 'ITM-004', 'Biryani & Rice Bowls', 'Aromatic dum biryanis served with cool cucumber raita', 'BOWL', 220.00, 1, 1, 1, 'assets/images/menu/group_biryani.jpg', 4, 'Lunch & Biryani', '#0D9488', 'veg', 'Biryani', 'Dum Handi', 15),
  ('55555555-5555-4555-8555-555555550005', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441002', '11111111-1111-4111-8111-111111111202', 'ITM-005', 'Grilled Sandwiches & Melts', 'Toasted sourdough melts and triple-decker club sandwiches', 'PLATE', 180.00, 1, 1, 1, 'assets/images/menu/group_sandwiches.jpg', 5, 'Breakfast & Bakery', '#DB2777', 'veg', 'Sandwiches', 'Grill Counter', 10),
  ('55555555-5555-4555-8555-555555550006', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441003', '11111111-1111-4111-8111-111111111201', 'ITM-006', 'South Indian Meals & Thali', 'Wholesome afternoon meals with rice, curries, papad & sweet', 'THALI', 170.00, 1, 1, 1, 'assets/images/menu/group_meals.jpg', 6, 'Lunch & Biryani', '#0D9488', 'veg', 'Meals', 'Meals Counter', 10),
  ('55555555-5555-4555-8555-555555550007', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441004', '11111111-1111-4111-8111-111111111201', 'ITM-007', 'Chinese & Starters', 'High-flame wok noodles and crispy Indo-Chinese starters', 'PLATE', 210.00, 1, 1, 1, 'assets/images/menu/group_chinese.jpg', 7, 'Chinese & Starters', '#EA580C', 'veg', 'Wok', 'Wok Station', 12),
  ('55555555-5555-4555-8555-555555550008', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441005', '11111111-1111-4111-8111-111111111201', 'ITM-008', 'Tandoor & Curries', 'Rich North Indian gravies paired with freshly baked naans', 'COMBO', 270.00, 1, 1, 1, 'assets/images/menu/group_tandoor.jpg', 8, 'Tandoor & Curries', '#4338CA', 'veg', 'Tandoor', 'Tandoor', 16),
  ('55555555-5555-4555-8555-555555550009', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441006', '11111111-1111-4111-8111-111111111202', 'ITM-009', 'Hot Coffee & Chai', 'Madras filter coffee, specialty espresso & spiced chai', 'CUP', 60.00, 1, 1, 1, 'assets/images/menu/group_hot_beverages.jpg', 9, 'Beverages & Desserts', '#7C3AED', 'veg', 'Hot Bev', 'Espresso Bar', 4),
  ('55555555-5555-4555-8555-555555550010', '11111111-1111-4111-8111-111111111101', '44444444-4444-4444-8444-444444441006', '11111111-1111-4111-8111-111111111203', 'ITM-010', 'Cold Coffee & Desserts', 'Iced lattes, blended cold coffees & warm chocolate brownies', 'GLASS', 190.00, 1, 1, 1, 'assets/images/menu/group_cold_desserts.jpg', 10, 'Beverages & Desserts', '#7C3AED', 'veg', 'Cold/Dessert', 'Cold Bar', 5);

INSERT IGNORE INTO item_variant (
  id, item_id, variant_name, base_rate, is_active, image_url, hsn_id,
  description, display_order, is_available, is_default, food_type, kitchen_name, preparation_time, is_featured, is_recommended
) VALUES
  -- Group 1: Dosa
  ('66666666-6666-4666-8666-666666660101', '55555555-5555-4555-8555-555555550001', 'Plain Dosa', 0.00, 1, 'assets/images/menu/dosa_plain.jpg', '11111111-1111-4111-8111-111111111201', 'Classic golden crispy plain dosa (inherits group rate)', 1, 1, 1, 'veg', 'PLAIN DOSA', 7, 0, 0),
  ('66666666-6666-4666-8666-666666660102', '55555555-5555-4555-8555-555555550001', 'Masala Dosa', 95.00, 1, 'assets/images/menu/dosa_masala.jpg', '11111111-1111-4111-8111-111111111201', 'Crisp dosa stuffed with spiced potato & onion masala', 2, 1, 0, 'veg', 'MASALA DOSA', 9, 1, 1),
  ('66666666-6666-4666-8666-666666660103', '55555555-5555-4555-8555-555555550001', 'Ghee Roast Dosa', 115.00, 1, 'assets/images/menu/dosa_ghee.jpg', '11111111-1111-4111-8111-111111111201', 'Tall conical crisp roast prepared with pure cow ghee', 3, 1, 0, 'veg', 'GHEE ROAST', 9, 1, 0),
  -- Group 2: Idli & Vada
  ('66666666-6666-4666-8666-666666660201', '55555555-5555-4555-8555-555555550002', 'Steamed Idli (2 pcs)', 0.00, 1, 'assets/images/menu/idli_plate.jpg', '11111111-1111-4111-8111-111111111201', 'Two fluffy steamed idlis with sambar & chutneys', 1, 1, 1, 'veg', 'IDLI 2PCS', 5, 0, 1),
  ('66666666-6666-4666-8666-666666660202', '55555555-5555-4555-8555-555555550002', 'Medu Vada (2 pcs)', 60.00, 1, 'assets/images/menu/medu_vada.jpg', '11111111-1111-4111-8111-111111111201', 'Crispy golden lentil doughnuts tempered with curry leaves', 2, 1, 0, 'veg', 'VADA 2PCS', 6, 0, 0),
  ('66666666-6666-4666-8666-666666660203', '55555555-5555-4555-8555-555555550002', 'Idli Vada Combo', 85.00, 1, 'assets/images/menu/idli_vada_combo.jpg', '11111111-1111-4111-8111-111111111201', 'Two soft idlis paired with one crispy medu vada', 3, 1, 0, 'veg', 'IDLI VADA COMBO', 6, 1, 1),
  -- Group 3: Morning Toast & Eggs
  ('66666666-6666-4666-8666-666666660301', '55555555-5555-4555-8555-555555550003', 'Butter Croissant', 0.00, 1, 'assets/images/menu/croissant.jpg', '11111111-1111-4111-8111-111111111202', 'Warm flaky French-butter laminated croissant', 1, 1, 1, 'veg', 'CROISSANT', 4, 0, 1),
  ('66666666-6666-4666-8666-666666660302', '55555555-5555-4555-8555-555555550003', 'Masala Cheese Omelette', 140.00, 1, 'assets/images/menu/omelette.jpg', '11111111-1111-4111-8111-111111111201', 'Three-egg masala omelette with cheddar & sourdough toast', 2, 1, 0, 'egg', 'CHEESE OMELETTE', 8, 0, 0),
  ('66666666-6666-4666-8666-666666660303', '55555555-5555-4555-8555-555555550003', 'Avocado Sourdough Toast', 190.00, 1, 'assets/images/menu/avocado_toast.jpg', '11111111-1111-4111-8111-111111111202', 'Smashed avocado, cherry tomatoes & toasted seeds on sourdough', 3, 1, 0, 'veg', 'AVO TOAST', 7, 1, 0),
  -- Group 4: Biryani & Rice Bowls
  ('66666666-6666-4666-8666-666666660401', '55555555-5555-4555-8555-555555550004', 'Veg Dum Biryani', 0.00, 1, 'assets/images/menu/veg_biryani.jpg', '11111111-1111-4111-8111-111111111201', 'Saffron basmati rice dum-cooked with paneer & garden vegetables', 1, 1, 1, 'veg', 'VEG BIRYANI', 14, 0, 1),
  ('66666666-6666-4666-8666-666666660402', '55555555-5555-4555-8555-555555550004', 'Hyderabadi Chicken Biryani', 280.00, 1, 'assets/images/menu/chicken_biryani.jpg', '11111111-1111-4111-8111-111111111201', 'Slow-cooked tender marinated chicken & fragrant basmati rice', 2, 1, 0, 'non-veg', 'CHICKEN BIRYANI', 16, 1, 1),
  ('66666666-6666-4666-8666-666666660403', '55555555-5555-4555-8555-555555550004', 'Egg Roast Biryani', 250.00, 1, 'assets/images/menu/egg_biryani.jpg', '11111111-1111-4111-8111-111111111201', 'Spiced pan-roasted eggs layered with aromatic biryani rice', 3, 1, 0, 'egg', 'EGG BIRYANI', 14, 0, 0),
  -- Group 5: Grilled Sandwiches & Melts
  ('66666666-6666-4666-8666-666666660501', '55555555-5555-4555-8555-555555550005', 'Triple Cheese Grilled Melt', 0.00, 1, 'assets/images/menu/cheese_sandwich.jpg', '11111111-1111-4111-8111-111111111202', 'Cheddar, mozzarella & herb cream cheese pressed on sourdough', 1, 1, 1, 'veg', 'CHEESE MELT', 8, 1, 1),
  ('66666666-6666-4666-8666-666666660502', '55555555-5555-4555-8555-555555550005', 'Peri Peri Chicken Club', 230.00, 1, 'assets/images/menu/chicken_club.jpg', '11111111-1111-4111-8111-111111111202', 'Triple-decker grilled peri-peri chicken club with salted fries', 2, 1, 0, 'non-veg', 'CHICKEN CLUB', 11, 0, 0),
  -- Group 6: South Indian Meals & Thali
  ('66666666-6666-4666-8666-666666660601', '55555555-5555-4555-8555-555555550006', 'Mini Veg Thali', 0.00, 1, 'assets/images/menu/mini_thali.jpg', '11111111-1111-4111-8111-111111111201', 'Two phulkas, dal tadka, seasonal sabzi, rice & raita', 1, 1, 1, 'veg', 'MINI THALI', 9, 0, 0),
  ('66666666-6666-4666-8666-666666660602', '55555555-5555-4555-8555-555555550006', 'Executive Banana Leaf Meal', 240.00, 1, 'assets/images/menu/full_meals.jpg', '11111111-1111-4111-8111-111111111201', 'Full traditional banana leaf spread with sambar, rasam, poriyal & payasam', 2, 1, 0, 'veg', 'FULL MEALS', 12, 1, 1),
  -- Group 7: Chinese & Starters
  ('66666666-6666-4666-8666-666666660701', '55555555-5555-4555-8555-555555550007', 'Crispy Chilli Paneer', 0.00, 1, 'assets/images/menu/chilli_paneer.jpg', '11111111-1111-4111-8111-111111111201', 'Wok-tossed cottage cheese cubes in spicy soy-chilli glaze', 1, 1, 1, 'veg', 'CHILLI PANEER', 11, 1, 1),
  ('66666666-6666-4666-8666-666666660702', '55555555-5555-4555-8555-555555550007', 'Chicken Lollipop (6 pcs)', 260.00, 1, 'assets/images/menu/chicken_lollipop.jpg', '11111111-1111-4111-8111-111111111201', 'Crispy drumettes tossed in house Schezwan glaze', 2, 1, 0, 'non-veg', 'CHICK LOLLIPOP', 14, 0, 1),
  ('66666666-6666-4666-8666-666666660703', '55555555-5555-4555-8555-555555550007', 'Veg Hakka Noodles', 190.00, 1, 'assets/images/menu/hakka_noodles.jpg', '11111111-1111-4111-8111-111111111201', 'Smoky wok-tossed noodles with crisp julienned veggies', 3, 1, 0, 'veg', 'HAKKA NOODLES', 10, 0, 0),
  -- Group 8: Tandoor & Curries
  ('66666666-6666-4666-8666-666666660801', '55555555-5555-4555-8555-555555550008', 'Paneer Butter Masala + 2 Naan', 0.00, 1, 'assets/images/menu/paneer_naan.jpg', '11111111-1111-4111-8111-111111111201', 'Velvety tomato-cashew makhani gravy with 2 soft butter naans', 1, 1, 1, 'veg', 'PBM + NAAN', 15, 0, 1),
  ('66666666-6666-4666-8666-666666660802', '55555555-5555-4555-8555-555555550008', 'Butter Chicken + 2 Garlic Naan', 320.00, 1, 'assets/images/menu/butter_chicken_naan.jpg', '11111111-1111-4111-8111-111111111201', 'Char-grilled chicken tikka simmered in rich makhani with garlic naan', 2, 1, 0, 'non-veg', 'BC + G.NAAN', 17, 1, 1),
  -- Group 9: Hot Coffee & Chai (All-Day)
  ('66666666-6666-4666-8666-666666660901', '55555555-5555-4555-8555-555555550009', 'Madras Filter Coffee', 0.00, 1, 'assets/images/menu/filter_coffee.jpg', '11111111-1111-4111-8111-111111111202', 'Traditional brass-brewed chicory decoction with frothy boiled milk', 1, 1, 1, 'veg', 'FILTER COFFEE', 3, 1, 1),
  ('66666666-6666-4666-8666-666666660902', '55555555-5555-4555-8555-555555550009', 'Artisan Cappuccino', 150.00, 1, 'assets/images/menu/cappuccino.jpg', '11111111-1111-4111-8111-111111111202', 'Double-shot 100% Arabica espresso with silky steamed microfoam', 2, 1, 0, 'veg', 'CAPPUCCINO', 4, 1, 1),
  ('66666666-6666-4666-8666-666666660903', '55555555-5555-4555-8555-555555550009', 'Ginger Masala Chai', 50.00, 1, 'assets/images/menu/masala_chai.jpg', '11111111-1111-4111-8111-111111111202', 'Freshly crushed ginger, cardamom & Assam CTC tea in clay kulhad', 3, 1, 0, 'veg', 'MASALA CHAI', 4, 0, 1),
  -- Group 10: Cold Coffee & Desserts (All-Day)
  ('66666666-6666-4666-8666-666666661001', '55555555-5555-4555-8555-555555550010', 'Iced Hazelnut Latte', 0.00, 1, 'assets/images/menu/iced_latte.jpg', '11111111-1111-4111-8111-111111111203', 'Chilled espresso poured over roasted hazelnut syrup & oat milk', 1, 1, 1, 'veg', 'ICED HAZELNUT', 4, 1, 1),
  ('66666666-6666-4666-8666-666666661002', '55555555-5555-4555-8555-555555550010', 'Classic Cold Coffee Frappe', 175.00, 1, 'assets/images/menu/cold_coffee.jpg', '11111111-1111-4111-8111-111111111203', 'Creamy ice-blended cold coffee topped with chocolate drizzle', 2, 1, 0, 'veg', 'COLD COFFEE', 5, 0, 1),
  ('66666666-6666-4666-8666-666666661003', '55555555-5555-4555-8555-555555550010', 'Warm Chocolate Brownie', 160.00, 1, 'assets/images/menu/brownie.jpg', '11111111-1111-4111-8111-111111111202', 'Rich dark chocolate fudge brownie served warm with ganache', 3, 1, 0, 'egg', 'CHOC BROWNIE', 4, 0, 1);

UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660101' WHERE id = '55555555-5555-4555-8555-555555550001' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660201' WHERE id = '55555555-5555-4555-8555-555555550002' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660301' WHERE id = '55555555-5555-4555-8555-555555550003' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660401' WHERE id = '55555555-5555-4555-8555-555555550004' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660501' WHERE id = '55555555-5555-4555-8555-555555550005' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660601' WHERE id = '55555555-5555-4555-8555-555555550006' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660701' WHERE id = '55555555-5555-4555-8555-555555550007' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660801' WHERE id = '55555555-5555-4555-8555-555555550008' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666660901' WHERE id = '55555555-5555-4555-8555-555555550009' AND default_variant_id IS NULL;
UPDATE item_master SET default_variant_id = '66666666-6666-4666-8666-666666661001' WHERE id = '55555555-5555-4555-8555-555555550010' AND default_variant_id IS NULL;

-- Link Item Groups to Menu Timings (Groups 0009 & 0010 intentionally omitted = All-Day)
INSERT IGNORE INTO item_menu_session (item_id, menu_session_id, company_id) VALUES
  ('55555555-5555-4555-8555-555555550001', '44444444-4444-4444-8444-444444440001', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550002', '44444444-4444-4444-8444-444444440001', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550003', '44444444-4444-4444-8444-444444440001', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550004', '44444444-4444-4444-8444-444444440002', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550004', '44444444-4444-4444-8444-444444440003', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550005', '44444444-4444-4444-8444-444444440002', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550006', '44444444-4444-4444-8444-444444440002', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550007', '44444444-4444-4444-8444-444444440003', '11111111-1111-4111-8111-111111111101'),
  ('55555555-5555-4555-8555-555555550008', '44444444-4444-4444-8444-444444440003', '11111111-1111-4111-8111-111111111101');

-- ─── 7. Stock & Inventory: Raw Materials & Variant Recipes ─────────────────────

INSERT IGNORE INTO raw_material (
  id, company_id, name, unit, opening_stock, reorder_level, cost_per_unit,
  category, storage_zone, pack_unit, pack_size, par_level, supplier_name, expiry_days, is_active
) VALUES
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001', '11111111-1111-4111-8111-111111111101', 'Arabica Espresso Beans',     'g',    3500.000,  1000.000, 1.4500, 'Coffee & Tea', 'Espresso Hopper', 'kg bag',   1000.000,  5000.000, 'Chikmagalur Roasters', 90, 1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002', '11111111-1111-4111-8111-111111111101', 'Filter Coffee Decoction',    'ml',   2400.000,  1200.000, 0.2500, 'Coffee & Tea', 'Bar Shelf',       'bottle',   1000.000,  4000.000, 'Kumbakonam Degree',    3,  1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', '11111111-1111-4111-8111-111111111101', 'Whole Dairy Milk',           'ml',  14000.000,  5000.000, 0.0640, 'Dairy',        'Bar Fridge',      'crate',    1000.000, 20000.000, 'Nandini Dairy',        2,  1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0004', '11111111-1111-4111-8111-111111111101', 'Oat Milk Barista Blend',     'ml',   1800.000,  2000.000, 0.2800, 'Dairy',        'Bar Fridge',      'carton',   1000.000,  6000.000, 'Alt Co India',         30, 1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', '11111111-1111-4111-8111-111111111101', 'Dosa & Idli Batter',         'g',   15000.000,  4000.000, 0.0750, 'Kitchen',      'Walk-in Cooler',  'tub',      5000.000, 20000.000, 'House Prep Kitchen',   2,  1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006', '11111111-1111-4111-8111-111111111101', 'Pure Desi Cow Ghee',         'ml',   1400.000,   600.000, 0.7200, 'Dairy',        'Hot Kitchen',     'tin',      1000.000,  3000.000, 'Gowardhan Foods',      60, 1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', '11111111-1111-4111-8111-111111111101', 'Aged Basmati Rice',          'g',   12000.000,  3000.000, 0.1400, 'Kitchen',      'Dry Store',       '5kg sack', 5000.000, 20000.000, 'India Gate Foods',     180,1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0008', '11111111-1111-4111-8111-111111111101', 'Fresh Malai Paneer',         'g',    3200.000,  1500.000, 0.4200, 'Dairy',        'Walk-in Cooler',  'block',    1000.000,  6000.000, 'Milky Mist',           4,  1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0009', '11111111-1111-4111-8111-111111111101', 'Marinated Chicken Cut',      'g',    4500.000,  2000.000, 0.3400, 'Kitchen',      'Freezer',         'pack',     1000.000,  8000.000, 'Licious Commercial',   3,  1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0010', '11111111-1111-4111-8111-111111111101', 'Sourdough & Bakery Loaves',  'unit',    18.000,    12.000, 38.0000,'Bakery',       'Dry Store',       'tray',       10.000,    40.000, 'Artisan Bakehouse',    2,  1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0011', '11111111-1111-4111-8111-111111111101', 'Hazelnut Flavour Syrup',     'ml',    700.000,   750.000, 0.8500, 'Syrups',       'Bar Shelf',       'bottle',    750.000,  2250.000, 'Monin India',          180,1),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0012', '11111111-1111-4111-8111-111111111101', 'Kraft Takeaway Meal Boxes',  'unit',   140.000,    50.000, 11.0000,'Packaging',    'Main Store',      'sleeve',     50.000,   250.000, 'EcoPack India',        365,1);

INSERT IGNORE INTO variant_recipe (id, item_variant_id, raw_material_id, qty_per_unit) VALUES
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0001', '66666666-6666-4666-8666-666666660101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', 140.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0002', '66666666-6666-4666-8666-666666660102', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', 150.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0003', '66666666-6666-4666-8666-666666660102', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006',  10.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0004', '66666666-6666-4666-8666-666666660103', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', 160.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0005', '66666666-6666-4666-8666-666666660103', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006',  30.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0006', '66666666-6666-4666-8666-666666660201', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', 130.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0007', '66666666-6666-4666-8666-666666660203', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', 180.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0008', '66666666-6666-4666-8666-666666660301', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0010',   1.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0009', '66666666-6666-4666-8666-666666660303', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0010',   1.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0010', '66666666-6666-4666-8666-666666660401', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', 160.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0011', '66666666-6666-4666-8666-666666660401', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0008',  60.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0012', '66666666-6666-4666-8666-666666660402', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', 170.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0013', '66666666-6666-4666-8666-666666660402', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0009', 150.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0014', '66666666-6666-4666-8666-666666660403', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', 160.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0015', '66666666-6666-4666-8666-666666660501', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0010',   1.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0016', '66666666-6666-4666-8666-666666660502', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0010',   1.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0017', '66666666-6666-4666-8666-666666660502', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0009', 110.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0018', '66666666-6666-4666-8666-666666660701', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0008', 180.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0019', '66666666-6666-4666-8666-666666660702', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0009', 200.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0020', '66666666-6666-4666-8666-666666660801', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0008', 160.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0021', '66666666-6666-4666-8666-666666660802', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0009', 180.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0022', '66666666-6666-4666-8666-666666660901', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002',  35.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0023', '66666666-6666-4666-8666-666666660901', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', 120.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0024', '66666666-6666-4666-8666-666666660902', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001',  18.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0025', '66666666-6666-4666-8666-666666660902', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', 180.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0026', '66666666-6666-4666-8666-666666661001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001',  18.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0027', '66666666-6666-4666-8666-666666661001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0004', 200.0000),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbb0028', '66666666-6666-4666-8666-666666661001', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0011',  25.0000);

-- ─── 8. Active Floor Sessions, Covers, Open Bills & Live KOTs ──────────────────
-- Table T1: Open with 2 active covers + Urgent 18m KOT + Pending 4m KOT
-- Table T3: Open with Bill Printed (yellow floor badge)
-- Table T6: Open with active Order KOT + Cancel KOT (Kitchen red cancel slip)

INSERT IGNORE INTO table_session (
  id, table_id, opened_by, company_id, waiter_id, waiter_name, opened_at, closed_at, status, total_pax
) VALUES
  ('77777777-7777-4777-8777-777777770001', '33333333-3333-4333-8333-333333331001', '22222222-2222-4222-8222-222222222004', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 22 MINUTE), NULL, 'open', 5),
  ('77777777-7777-4777-8777-777777770002', '33333333-3333-4333-8333-333333331003', '22222222-2222-4222-8222-222222222005', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222005', 'Priya Sharma', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 35 MINUTE), NULL, 'open', 2),
  ('77777777-7777-4777-8777-777777770003', '33333333-3333-4333-8333-333333331006', '22222222-2222-4222-8222-222222222005', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222005', 'Priya Sharma', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 10 MINUTE), NULL, 'open', 3);

INSERT IGNORE INTO table_cover (
  id, table_session_id, company_id, cover_number, label, pax, status
) VALUES
  ('77777777-7777-4777-8777-777777771001', '77777777-7777-4777-8777-777777770001', '11111111-1111-4111-8111-111111111101', 1, 'Family', 3, 'active'),
  ('77777777-7777-4777-8777-777777771002', '77777777-7777-4777-8777-777777770001', '11111111-1111-4111-8111-111111111101', 2, 'Guest',  2, 'active'),
  ('77777777-7777-4777-8777-777777771003', '77777777-7777-4777-8777-777777770002', '11111111-1111-4111-8111-111111111101', 1, NULL,     2, 'active'),
  ('77777777-7777-4777-8777-777777771004', '77777777-7777-4777-8777-777777770003', '11111111-1111-4111-8111-111111111101', 1, NULL,     3, 'active');

INSERT IGNORE INTO bill_master (
  id, company_id, table_session_id, cover_id, billed_by, bill_number, bill_type, bill_date,
  subtotal, discount_amount, discount_type, discount_value, taxable_amount,
  cgst_amount, sgst_amount, igst_amount, round_off, total_amount, net_sales,
  amount_paid, change_amount, payment_mode, status, is_printed, printed_at, print_count,
  table_id, table_name, pax, cover_count, waiter_id, waiter_name, fy, business_date
) VALUES
  ('88888888-8888-4888-8888-888888880001', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770001', '77777777-7777-4777-8777-777777771001', '22222222-2222-4222-8222-222222222004',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000014'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 18 MINUTE),
   560.00, 0.00, NULL, NULL, 560.00, 14.00, 14.00, 0.00, 0.00, 588.00, 560.00,
   0.00, 0.00, 'cash', 'open', 0, NULL, 0,
   '33333333-3333-4333-8333-333333331001', 'T1', 3, 1, '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),
  ('88888888-8888-4888-8888-888888880002', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770001', '77777777-7777-4777-8777-777777771002', '22222222-2222-4222-8222-222222222004',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000015'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 MINUTE),
   430.00, 0.00, NULL, NULL, 430.00, 10.75, 10.75, 0.00, 0.50, 452.00, 430.00,
   0.00, 0.00, 'cash', 'open', 0, NULL, 0,
   '33333333-3333-4333-8333-333333331001', 'T1', 2, 1, '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),
  ('88888888-8888-4888-8888-888888880003', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770002', '77777777-7777-4777-8777-777777771003', '22222222-2222-4222-8222-222222222005',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000016'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 30 MINUTE),
   410.00, 0.00, NULL, NULL, 410.00, 10.25, 10.25, 0.00, 0.50, 431.00, 410.00,
   0.00, 0.00, 'cash', 'open', 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 MINUTE), 1,
   '33333333-3333-4333-8333-333333331003', 'T3', 2, 1, '22222222-2222-4222-8222-222222222005', 'Priya Sharma',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),
  ('88888888-8888-4888-8888-888888880004', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770003', '77777777-7777-4777-8777-777777771004', '22222222-2222-4222-8222-222222222005',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000017'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 MINUTE),
   590.00, 0.00, NULL, NULL, 590.00, 27.10, 27.10, 0.00, -0.20, 644.00, 590.00,
   0.00, 0.00, 'cash', 'open', 0, NULL, 0,
   '33333333-3333-4333-8333-333333331006', 'T6', 3, 1, '22222222-2222-4222-8222-222222222005', 'Priya Sharma',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)));

INSERT IGNORE INTO bill_item (
  id, bill_id, item_id, variant_id, item_name_snapshot, rate_snapshot, qty,
  gross_amount, discount_amount, hsn_code_snapshot, gst_rate_snapshot,
  cgst_amount, sgst_amount, igst_amount, net_amount, notes, kot_status, menu_session_id, out_of_time
) VALUES
  ('88888888-8888-4888-8888-888888881001', '88888888-8888-4888-8888-888888880001', '55555555-5555-4555-8555-555555550004', '66666666-6666-4666-8666-666666660401', 'Veg Dum Biryani',            220.00, 2.000, 440.00, 0.00, '996331',  5.00, 11.00, 11.00, 0.00, 462.00, 'Extra raita',   'in_progress', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888881002', '88888888-8888-4888-8888-888888880001', '55555555-5555-4555-8555-555555550009', '66666666-6666-4666-8666-666666660901', 'Madras Filter Coffee',        60.00, 2.000, 120.00, 0.00, '996332',  5.00,  3.00,  3.00, 0.00, 126.00, 'Less sugar',    'done',        NULL,                                   0),
  ('88888888-8888-4888-8888-888888881003', '88888888-8888-4888-8888-888888880002', '55555555-5555-4555-8555-555555550004', '66666666-6666-4666-8666-666666660402', 'Hyderabadi Chicken Biryani', 280.00, 1.000, 280.00, 0.00, '996331',  5.00,  7.00,  7.00, 0.00, 294.00, 'Medium spice',  'pending',     '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888881004', '88888888-8888-4888-8888-888888880002', '55555555-5555-4555-8555-555555550009', '66666666-6666-4666-8666-666666660902', 'Artisan Cappuccino',         150.00, 1.000, 150.00, 0.00, '996332',  5.00,  3.75,  3.75, 0.00, 157.50, NULL,            'pending',     NULL,                                   0),
  ('88888888-8888-4888-8888-888888881005', '88888888-8888-4888-8888-888888880003', '55555555-5555-4555-8555-555555550005', '66666666-6666-4666-8666-666666660501', 'Triple Cheese Grilled Melt', 180.00, 1.000, 180.00, 0.00, '996332',  5.00,  4.50,  4.50, 0.00, 189.00, NULL,            'done',        '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888881006', '88888888-8888-4888-8888-888888880003', '55555555-5555-4555-8555-555555550005', '66666666-6666-4666-8666-666666660502', 'Peri Peri Chicken Club',     230.00, 1.000, 230.00, 0.00, '996332',  5.00,  5.75,  5.75, 0.00, 241.50, 'Crisp fries',   'done',        '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888881007', '88888888-8888-4888-8888-888888880004', '55555555-5555-4555-8555-555555550007', '66666666-6666-4666-8666-666666660701', 'Crispy Chilli Paneer',       210.00, 1.000, 210.00, 0.00, '996331',  5.00,  5.25,  5.25, 0.00, 220.50, 'Extra spicy',   'pending',     '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888881008', '88888888-8888-4888-8888-888888880004', '55555555-5555-4555-8555-555555550007', '66666666-6666-4666-8666-666666660703', 'Veg Hakka Noodles',          190.00, 1.000, 190.00, 0.00, '996331',  5.00,  4.75,  4.75, 0.00, 199.50, NULL,            'pending',     '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888881009', '88888888-8888-4888-8888-888888880004', '55555555-5555-4555-8555-555555550010', '66666666-6666-4666-8666-666666661001', 'Iced Hazelnut Latte',        190.00, 1.000, 190.00, 0.00, '210690', 18.00, 17.10, 17.10, 0.00, 224.20, 'Less ice',      'pending',     NULL,                                   0);

INSERT IGNORE INTO kot_master (
  id, bill_id, company_id, table_session_id, cover_id, kot_number, kind, cancel_reason,
  status, is_printed, seen_at, waiter_id, entered_by, created_by, created_at
) VALUES
  ('99999999-9999-4999-8999-999999990001', '88888888-8888-4888-8888-888888880001', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770001', '77777777-7777-4777-8777-777777771001', 'K-0001', 'order',  NULL,         'in_progress', 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 17 MINUTE), '22222222-2222-4222-8222-222222222004', '22222222-2222-4222-8222-222222222004', '22222222-2222-4222-8222-222222222004', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 18 MINUTE)),
  ('99999999-9999-4999-8999-999999990002', '88888888-8888-4888-8888-888888880002', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770001', '77777777-7777-4777-8777-777777771002', 'K-0002', 'order',  NULL,         'pending',     1, NULL,                                           '22222222-2222-4222-8222-222222222004', '22222222-2222-4222-8222-222222222004', '22222222-2222-4222-8222-222222222004', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 MINUTE)),
  ('99999999-9999-4999-8999-999999990003', '88888888-8888-4888-8888-888888880003', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770002', '77777777-7777-4777-8777-777777771003', 'K-0003', 'order',  NULL,         'done',        1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 29 MINUTE), '22222222-2222-4222-8222-222222222005', '22222222-2222-4222-8222-222222222005', '22222222-2222-4222-8222-222222222005', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 30 MINUTE)),
  ('99999999-9999-4999-8999-999999990004', '88888888-8888-4888-8888-888888880004', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770003', '77777777-7777-4777-8777-777777771004', 'K-0004', 'order',  NULL,         'pending',     1, NULL,                                           '22222222-2222-4222-8222-222222222005', '22222222-2222-4222-8222-222222222005', '22222222-2222-4222-8222-222222222005', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 MINUTE)),
  ('99999999-9999-4999-8999-999999990005', '88888888-8888-4888-8888-888888880004', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770003', '77777777-7777-4777-8777-777777771004', 'K-0005', 'cancel', 'Wrong item', 'pending',     1, NULL,                                           '22222222-2222-4222-8222-222222222005', '22222222-2222-4222-8222-222222222003', '22222222-2222-4222-8222-222222222003', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 MINUTE));

INSERT IGNORE INTO kot_item (id, kot_id, bill_item_id, qty, notes, status) VALUES
  ('99999999-9999-4999-8999-999999991001', '99999999-9999-4999-8999-999999990001', '88888888-8888-4888-8888-888888881001', 2.000, 'Extra raita',  'in_progress'),
  ('99999999-9999-4999-8999-999999991002', '99999999-9999-4999-8999-999999990001', '88888888-8888-4888-8888-888888881002', 2.000, 'Less sugar',   'done'),
  ('99999999-9999-4999-8999-999999991003', '99999999-9999-4999-8999-999999990002', '88888888-8888-4888-8888-888888881003', 1.000, 'Medium spice', 'pending'),
  ('99999999-9999-4999-8999-999999991004', '99999999-9999-4999-8999-999999990002', '88888888-8888-4888-8888-888888881004', 1.000, NULL,           'pending'),
  ('99999999-9999-4999-8999-999999991005', '99999999-9999-4999-8999-999999990003', '88888888-8888-4888-8888-888888881005', 1.000, NULL,           'done'),
  ('99999999-9999-4999-8999-999999991006', '99999999-9999-4999-8999-999999990003', '88888888-8888-4888-8888-888888881006', 1.000, 'Crisp fries',  'done'),
  ('99999999-9999-4999-8999-999999991007', '99999999-9999-4999-8999-999999990004', '88888888-8888-4888-8888-888888881007', 1.000, 'Extra spicy',  'pending'),
  ('99999999-9999-4999-8999-999999991008', '99999999-9999-4999-8999-999999990004', '88888888-8888-4888-8888-888888881008', 1.000, NULL,           'pending'),
  ('99999999-9999-4999-8999-999999991009', '99999999-9999-4999-8999-999999990004', '88888888-8888-4888-8888-888888881009', 1.000, 'Less ice',     'pending'),
  ('99999999-9999-4999-8999-999999991010', '99999999-9999-4999-8999-999999990005', '88888888-8888-4888-8888-888888881008', 1.000, 'Cancelled by customer', 'pending');

-- ─── 9. Settled & Historical Bills (Today + Last 6 Days) for Reports & History ─

INSERT IGNORE INTO table_session (
  id, table_id, opened_by, company_id, waiter_id, waiter_name, opened_at, closed_at, status, total_pax
) VALUES
  ('77777777-7777-4777-8777-777777770011', '33333333-3333-4333-8333-333333331002', '22222222-2222-4222-8222-222222222004', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 220 MINUTE), DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 185 MINUTE), 'billed', 3),
  ('77777777-7777-4777-8777-777777770012', '33333333-3333-4333-8333-333333331004', '22222222-2222-4222-8222-222222222005', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222005', 'Priya Sharma', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 160 MINUTE), DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 120 MINUTE), 'billed', 4),
  ('77777777-7777-4777-8777-777777770013', '33333333-3333-4333-8333-333333331005', '22222222-2222-4222-8222-222222222004', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 DAY),      DATE_ADD(DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 DAY), INTERVAL 40 MINUTE), 'billed', 4),
  ('77777777-7777-4777-8777-777777770014', '33333333-3333-4333-8333-333333331007', '22222222-2222-4222-8222-222222222004', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 DAY),      DATE_ADD(DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 DAY), INTERVAL 45 MINUTE), 'billed', 2),
  ('77777777-7777-4777-8777-777777770015', '33333333-3333-4333-8333-333333331008', '22222222-2222-4222-8222-222222222005', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222005', 'Priya Sharma', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 3 DAY),      DATE_ADD(DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 3 DAY), INTERVAL 50 MINUTE), 'billed', 5),
  ('77777777-7777-4777-8777-777777770016', '33333333-3333-4333-8333-333333331009', '22222222-2222-4222-8222-222222222003', '11111111-1111-4111-8111-111111111101', NULL,                                   NULL,           DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 DAY),      DATE_ADD(DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 DAY), INTERVAL 35 MINUTE), 'billed', 3),
  ('77777777-7777-4777-8777-777777770017', '33333333-3333-4333-8333-333333331010', '22222222-2222-4222-8222-222222222005', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222005', 'Priya Sharma', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 5 DAY),      DATE_ADD(DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 5 DAY), INTERVAL 55 MINUTE), 'billed', 6),
  ('77777777-7777-4777-8777-777777770018', '33333333-3333-4333-8333-333333331001', '22222222-2222-4222-8222-222222222004', '11111111-1111-4111-8111-111111111101', '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 DAY),      DATE_ADD(DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 DAY), INTERVAL 40 MINUTE), 'billed', 2);

INSERT IGNORE INTO table_cover (
  id, table_session_id, company_id, cover_number, label, pax, status
) VALUES
  ('77777777-7777-4777-8777-777777771011', '77777777-7777-4777-8777-777777770011', '11111111-1111-4111-8111-111111111101', 1, NULL, 3, 'billed'),
  ('77777777-7777-4777-8777-777777771012', '77777777-7777-4777-8777-777777770012', '11111111-1111-4111-8111-111111111101', 1, NULL, 2, 'billed'),
  ('77777777-7777-4777-8777-777777771013', '77777777-7777-4777-8777-777777770012', '11111111-1111-4111-8111-111111111101', 2, NULL, 2, 'billed'),
  ('77777777-7777-4777-8777-777777771014', '77777777-7777-4777-8777-777777770013', '11111111-1111-4111-8111-111111111101', 1, NULL, 4, 'billed'),
  ('77777777-7777-4777-8777-777777771015', '77777777-7777-4777-8777-777777770014', '11111111-1111-4111-8111-111111111101', 1, NULL, 2, 'billed'),
  ('77777777-7777-4777-8777-777777771016', '77777777-7777-4777-8777-777777770015', '11111111-1111-4111-8111-111111111101', 1, NULL, 5, 'billed'),
  ('77777777-7777-4777-8777-777777771017', '77777777-7777-4777-8777-777777770016', '11111111-1111-4111-8111-111111111101', 1, NULL, 3, 'billed'),
  ('77777777-7777-4777-8777-777777771018', '77777777-7777-4777-8777-777777770017', '11111111-1111-4111-8111-111111111101', 1, NULL, 6, 'billed'),
  ('77777777-7777-4777-8777-777777771019', '77777777-7777-4777-8777-777777770018', '11111111-1111-4111-8111-111111111101', 1, NULL, 2, 'billed');

INSERT IGNORE INTO bill_master (
  id, company_id, table_session_id, cover_id, billed_by, bill_number, bill_type, bill_date,
  subtotal, discount_amount, discount_type, discount_value, taxable_amount,
  cgst_amount, sgst_amount, igst_amount, round_off, total_amount, net_sales,
  amount_paid, change_amount, payment_mode, status, notes, is_printed, printed_at, print_count,
  table_id, table_name, pax, cover_count, settlement_no, waiter_id, waiter_name, fy, business_date
) VALUES
  -- Today: Morning breakfast on T2 (Ravi, UPI)
  ('88888888-8888-4888-8888-888888880011', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770011', '77777777-7777-4777-8777-777777771011', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000001'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 185 MINUTE),
   420.00, 0.00, NULL, NULL, 420.00, 10.50, 10.50, 0.00, 0.00, 441.00, 420.00, 441.00, 0.00, 'upi', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 185 MINUTE), 1,
   '33333333-3333-4333-8333-333333331002', 'T2', 3, 1, NULL, '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),

  -- Today: Combined 2-cover bill on T4 (Priya, Card, 10% discount)
  ('88888888-8888-4888-8888-888888880012', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770012', '77777777-7777-4777-8777-777777771012', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000002'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 120 MINUTE),
   520.00, 52.00, 'percent', 10.00, 468.00, 11.70, 11.70, 0.00, -0.40, 491.00, 468.00, 491.00, 0.00, 'card', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 120 MINUTE), 1,
   '33333333-3333-4333-8333-333333331004', 'T4', 4, 2,
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000002'),
   '22222222-2222-4222-8222-222222222005', 'Priya Sharma',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),

  ('88888888-8888-4888-8888-888888880013', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770012', '77777777-7777-4777-8777-777777771013', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000003'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 120 MINUTE),
   340.00, 34.00, 'percent', 10.00, 306.00, 7.65, 7.65, 0.00, -0.30, 321.00, 306.00, 321.00, 0.00, 'card', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 120 MINUTE), 1,
   '33333333-3333-4333-8333-333333331004', 'T4', 4, 2,
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000002'),
   '22222222-2222-4222-8222-222222222005', 'Priya Sharma',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),

  -- Today: Takeaway bill (Cashier, Cash)
  ('88888888-8888-4888-8888-888888880014', '11111111-1111-4111-8111-111111111101', NULL, NULL, '22222222-2222-4222-8222-222222222003',
   CONCAT('TA/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000001'),
   'takeaway', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 90 MINUTE),
   310.00, 0.00, NULL, NULL, 310.00, 20.10, 20.10, 0.00, -0.20, 350.00, 310.00, 500.00, 150.00, 'cash', 'paid', 'Counter takeaway', 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 90 MINUTE), 1,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL,
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),

  -- Today: Cancelled bill for audit visibility
  ('88888888-8888-4888-8888-888888880015', '11111111-1111-4111-8111-111111111101', NULL, NULL, '22222222-2222-4222-8222-222222222003',
   CONCAT('TA/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000002'),
   'takeaway', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 75 MINUTE),
   190.00, 0.00, NULL, NULL, 190.00, 4.75, 4.75, 0.00, 0.50, 200.00, 190.00, 0.00, 0.00, 'cash', 'cancelled', 'Cancelled: Customer changed order', 0, NULL, 0,
   NULL, NULL, NULL, NULL, NULL, NULL, NULL,
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE))),

  -- Yesterday (-1 day): T5 (Ravi, Cash, includes out_of_time Masala Dosa in afternoon)
  ('88888888-8888-4888-8888-888888880016', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770013', '77777777-7777-4777-8777-777777771014', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000004'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 DAY),
   780.00, 0.00, NULL, NULL, 780.00, 19.50, 19.50, 0.00, 0.00, 819.00, 780.00, 819.00, 0.00, 'cash', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 DAY), 1,
   '33333333-3333-4333-8333-333333331005', 'T5', 4, 1, NULL, '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_SUB(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), INTERVAL 1 DAY))),

  -- -2 days: T7 (Ravi, UPI)
  ('88888888-8888-4888-8888-888888880017', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770014', '77777777-7777-4777-8777-777777771015', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000005'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 DAY),
   640.00, 32.00, 'percent', 5.00, 608.00, 15.20, 15.20, 0.00, -0.40, 638.00, 608.00, 638.00, 0.00, 'upi', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 DAY), 1,
   '33333333-3333-4333-8333-333333331007', 'T7', 2, 1, NULL, '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_SUB(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), INTERVAL 2 DAY))),

  -- -3 days: T8 (Priya, Card)
  ('88888888-8888-4888-8888-888888880018', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770015', '77777777-7777-4777-8777-777777771016', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000006'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 3 DAY),
   1060.00, 0.00, NULL, NULL, 1060.00, 26.50, 26.50, 0.00, 0.00, 1113.00, 1060.00, 1113.00, 0.00, 'card', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 3 DAY), 1,
   '33333333-3333-4333-8333-333333331008', 'T8', 5, 1, NULL, '22222222-2222-4222-8222-222222222005', 'Priya Sharma',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_SUB(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), INTERVAL 3 DAY))),

  -- -4 days: T9 (No waiter assigned, Cash)
  ('88888888-8888-4888-8888-888888880019', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770016', '77777777-7777-4777-8777-777777771017', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000007'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 DAY),
   580.00, 0.00, NULL, NULL, 580.00, 14.50, 14.50, 0.00, 0.00, 609.00, 580.00, 609.00, 0.00, 'cash', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 DAY), 1,
   '33333333-3333-4333-8333-333333331009', 'T9', 3, 1, NULL, NULL, NULL,
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_SUB(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), INTERVAL 4 DAY))),

  -- -5 days: T10 (Priya, UPI, flat Rs 50 discount)
  ('88888888-8888-4888-8888-888888880020', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770017', '77777777-7777-4777-8777-777777771018', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000008'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 5 DAY),
   1180.00, 50.00, 'flat', 50.00, 1130.00, 28.25, 28.25, 0.00, 0.50, 1187.00, 1130.00, 1187.00, 0.00, 'upi', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 5 DAY), 1,
   '33333333-3333-4333-8333-333333331010', 'T10', 6, 1, NULL, '22222222-2222-4222-8222-222222222005', 'Priya Sharma',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_SUB(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), INTERVAL 5 DAY))),

  -- -6 days: T1 (Ravi, Cash)
  ('88888888-8888-4888-8888-888888880021', '11111111-1111-4111-8111-111111111101', '77777777-7777-4777-8777-777777770018', '77777777-7777-4777-8777-777777771019', '22222222-2222-4222-8222-222222222003',
   CONCAT('DEMO/', CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')), '/000009'),
   'dine_in', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 DAY),
   490.00, 0.00, NULL, NULL, 490.00, 12.25, 12.25, 0.00, 0.50, 515.00, 490.00, 515.00, 0.00, 'cash', 'paid', NULL, 1, DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 DAY), 1,
   '33333333-3333-4333-8333-333333331001', 'T1', 2, 1, NULL, '22222222-2222-4222-8222-222222222004', 'Ravi Kumar',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   DATE(DATE_SUB(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), INTERVAL 6 DAY)));

INSERT IGNORE INTO bill_cover (id, bill_id, cover_id, cover_number, pax, cover_subtotal) VALUES
  ('88888888-8888-4888-8888-888888883001', '88888888-8888-4888-8888-888888880012', '77777777-7777-4777-8777-777777771012', 1, 2, 520.00),
  ('88888888-8888-4888-8888-888888883002', '88888888-8888-4888-8888-888888880013', '77777777-7777-4777-8777-777777771013', 2, 2, 340.00);

INSERT IGNORE INTO bill_item (
  id, bill_id, item_id, variant_id, item_name_snapshot, rate_snapshot, qty,
  gross_amount, discount_amount, hsn_code_snapshot, gst_rate_snapshot,
  cgst_amount, sgst_amount, igst_amount, net_amount, notes, kot_status, menu_session_id, out_of_time
) VALUES
  ('88888888-8888-4888-8888-888888882001', '88888888-8888-4888-8888-888888880011', '55555555-5555-4555-8555-555555550001', '66666666-6666-4666-8666-666666660102', 'Masala Dosa',                95.00, 2.000, 190.00, 0.00, '996331',  5.00,  4.75,  4.75, 0.00, 199.50, NULL, 'done', '44444444-4444-4444-8444-444444440001', 0),
  ('88888888-8888-4888-8888-888888882002', '88888888-8888-4888-8888-888888880011', '55555555-5555-4555-8555-555555550002', '66666666-6666-4666-8666-666666660203', 'Idli Vada Combo',            85.00, 2.000, 170.00, 0.00, '996331',  5.00,  4.25,  4.25, 0.00, 178.50, NULL, 'done', '44444444-4444-4444-8444-444444440001', 0),
  ('88888888-8888-4888-8888-888888882003', '88888888-8888-4888-8888-888888880011', '55555555-5555-4555-8555-555555550009', '66666666-6666-4666-8666-666666660901', 'Madras Filter Coffee',       60.00, 1.000,  60.00, 0.00, '996332',  5.00,  1.50,  1.50, 0.00,  63.00, NULL, 'done', NULL,                                   0),
  ('88888888-8888-4888-8888-888888882004', '88888888-8888-4888-8888-888888880012', '55555555-5555-4555-8555-555555550004', '66666666-6666-4666-8666-666666660402', 'Hyderabadi Chicken Biryani',280.00, 1.000, 280.00, 28.00,'996331',  5.00,  6.30,  6.30, 0.00, 264.60, NULL, 'done', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888882005', '88888888-8888-4888-8888-888888880012', '55555555-5555-4555-8555-555555550006', '66666666-6666-4666-8666-666666660602', 'Executive Banana Leaf Meal',240.00, 1.000, 240.00, 24.00,'996331',  5.00,  5.40,  5.40, 0.00, 226.80, NULL, 'done', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888882006', '88888888-8888-4888-8888-888888880013', '55555555-5555-4555-8555-555555550005', '66666666-6666-4666-8666-666666660501', 'Triple Cheese Grilled Melt',180.00, 1.000, 180.00, 18.00,'996332',  5.00,  4.05,  4.05, 0.00, 170.10, NULL, 'done', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888882007', '88888888-8888-4888-8888-888888880013', '55555555-5555-4555-8555-555555550010', '66666666-6666-4666-8666-666666661003', 'Warm Chocolate Brownie',    160.00, 1.000, 160.00, 16.00,'996332',  5.00,  3.60,  3.60, 0.00, 151.20, NULL, 'done', NULL,                                   0),
  ('88888888-8888-4888-8888-888888882008', '88888888-8888-4888-8888-888888880014', '55555555-5555-4555-8555-555555550010', '66666666-6666-4666-8666-666666661001', 'Iced Hazelnut Latte',       190.00, 1.000, 190.00,  0.00,'210690', 18.00, 17.10, 17.10, 0.00, 224.20, NULL, 'done', NULL,                                   0),
  ('88888888-8888-4888-8888-888888882009', '88888888-8888-4888-8888-888888880014', '55555555-5555-4555-8555-555555550003', '66666666-6666-4666-8666-666666660301', 'Butter Croissant',          120.00, 1.000, 120.00,  0.00,'996332',  5.00,  3.00,  3.00, 0.00, 126.00, NULL, 'done', '44444444-4444-4444-8444-444444440001', 0),
  ('88888888-8888-4888-8888-888888882010', '88888888-8888-4888-8888-888888880015', '55555555-5555-4555-8555-555555550003', '66666666-6666-4666-8666-666666660303', 'Avocado Sourdough Toast',   190.00, 1.000, 190.00,  0.00,'996332',  5.00,  4.75,  4.75, 0.00, 199.50, NULL, 'cancelled', '44444444-4444-4444-8444-444444440001', 0),
  ('88888888-8888-4888-8888-888888882011', '88888888-8888-4888-8888-888888880016', '55555555-5555-4555-8555-555555550008', '66666666-6666-4666-8666-666666660801', 'Paneer Butter Masala + 2 Naan',270.00, 1.000,270.00, 0.00,'996331', 5.00,  6.75,  6.75, 0.00, 283.50, NULL, 'done', '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888882012', '88888888-8888-4888-8888-888888880016', '55555555-5555-4555-8555-555555550008', '66666666-6666-4666-8666-666666660802', 'Butter Chicken + 2 Garlic Naan',320.00,1.000,320.00, 0.00,'996331', 5.00,  8.00,  8.00, 0.00, 336.00, NULL, 'done', '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888882013', '88888888-8888-4888-8888-888888880016', '55555555-5555-4555-8555-555555550001', '66666666-6666-4666-8666-666666660102', 'Masala Dosa',               95.00, 2.000, 190.00,  0.00,'996331',  5.00,  4.75,  4.75, 0.00, 199.50, 'Special request', 'done', '44444444-4444-4444-8444-444444440002', 1),
  ('88888888-8888-4888-8888-888888882014', '88888888-8888-4888-8888-888888880017', '55555555-5555-4555-8555-555555550004', '66666666-6666-4666-8666-666666660401', 'Veg Dum Biryani',          220.00, 2.000, 440.00, 22.00,'996331',  5.00, 10.45, 10.45, 0.00, 438.90, NULL, 'done', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888882015', '88888888-8888-4888-8888-888888880017', '55555555-5555-4555-8555-555555550009', '66666666-6666-4666-8666-666666660903', 'Ginger Masala Chai',        50.00, 4.000, 200.00, 10.00,'996332',  5.00,  4.75,  4.75, 0.00, 199.50, NULL, 'done', NULL,                                   0),
  ('88888888-8888-4888-8888-888888882016', '88888888-8888-4888-8888-888888880018', '55555555-5555-4555-8555-555555550007', '66666666-6666-4666-8666-666666660702', 'Chicken Lollipop (6 pcs)', 260.00, 2.000, 520.00,  0.00,'996331',  5.00, 13.00, 13.00, 0.00, 546.00, NULL, 'done', '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888882017', '88888888-8888-4888-8888-888888880018', '55555555-5555-4555-8555-555555550008', '66666666-6666-4666-8666-666666660801', 'Paneer Butter Masala + 2 Naan',270.00,2.000,540.00, 0.00,'996331', 5.00, 13.50, 13.50, 0.00, 567.00, NULL, 'done', '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888882018', '88888888-8888-4888-8888-888888880019', '55555555-5555-4555-8555-555555550004', '66666666-6666-4666-8666-666666660403', 'Egg Roast Biryani',        250.00, 1.000, 250.00,  0.00,'996331',  5.00,  6.25,  6.25, 0.00, 262.50, NULL, 'done', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888882019', '88888888-8888-4888-8888-888888880019', '55555555-5555-4555-8555-555555550006', '66666666-6666-4666-8666-666666660601', 'Mini Veg Thali',           170.00, 1.000, 170.00,  0.00,'996331',  5.00,  4.25,  4.25, 0.00, 178.50, NULL, 'done', '44444444-4444-4444-8444-444444440002', 0),
  ('88888888-8888-4888-8888-888888882020', '88888888-8888-4888-8888-888888880019', '55555555-5555-4555-8555-555555550010', '66666666-6666-4666-8666-666666661003', 'Warm Chocolate Brownie',   160.00, 1.000, 160.00,  0.00,'996332',  5.00,  4.00,  4.00, 0.00, 168.00, NULL, 'done', NULL,                                   0),
  ('88888888-8888-4888-8888-888888882021', '88888888-8888-4888-8888-888888880020', '55555555-5555-4555-8555-555555550008', '66666666-6666-4666-8666-666666660802', 'Butter Chicken + 2 Garlic Naan',320.00,2.000,640.00,27.12,'996331', 5.00, 15.32, 15.32, 0.00, 643.52, NULL, 'done', '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888882022', '88888888-8888-4888-8888-888888880020', '55555555-5555-4555-8555-555555550007', '66666666-6666-4666-8666-666666660701', 'Crispy Chilli Paneer',     210.00, 2.000, 420.00, 17.80,'996331',  5.00, 10.06, 10.06, 0.00, 422.32, NULL, 'done', '44444444-4444-4444-8444-444444440003', 0),
  ('88888888-8888-4888-8888-888888882023', '88888888-8888-4888-8888-888888880020', '55555555-5555-4555-8555-555555550009', '66666666-6666-4666-8666-666666660901', 'Madras Filter Coffee',      60.00, 2.000, 120.00,  5.08,'996332',  5.00,  2.87,  2.87, 0.00, 120.66, NULL, 'done', NULL,                                   0),
  ('88888888-8888-4888-8888-888888882024', '88888888-8888-4888-8888-888888880021', '55555555-5555-4555-8555-555555550001', '66666666-6666-4666-8666-666666660103', 'Ghee Roast Dosa',          115.00, 2.000, 230.00,  0.00,'996331',  5.00,  5.75,  5.75, 0.00, 241.50, NULL, 'done', '44444444-4444-4444-8444-444444440001', 0),
  ('88888888-8888-4888-8888-888888882025', '88888888-8888-4888-8888-888888880021', '55555555-5555-4555-8555-555555550003', '66666666-6666-4666-8666-666666660302', 'Masala Cheese Omelette',   140.00, 1.000, 140.00,  0.00,'996331',  5.00,  3.50,  3.50, 0.00, 147.00, NULL, 'done', '44444444-4444-4444-8444-444444440001', 0),
  ('88888888-8888-4888-8888-888888882026', '88888888-8888-4888-8888-888888880021', '55555555-5555-4555-8555-555555550003', '66666666-6666-4666-8666-666666660301', 'Butter Croissant',         120.00, 1.000, 120.00,  0.00,'996332',  5.00,  3.00,  3.00, 0.00, 126.00, NULL, 'done', '44444444-4444-4444-8444-444444440001', 0);

-- ─── 10. Stock Ledger Movements (GRN, Consumption, Waste, Audit) ──────────────

INSERT IGNORE INTO stock_ledger (
  id, company_id, raw_material_id, movement_type, qty, unit_cost, kot_item_id, staff_id, note, shift_label, created_at
) VALUES
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0001', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001', 'purchase',       1000.000000, 1.4500, NULL,                                   '22222222-2222-4222-8222-222222222002', 'GRN Roastery Batch #402', 'Morning',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 DAY)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0002', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', 'purchase',       6000.000000, 0.0640, NULL,                                   '22222222-2222-4222-8222-222222222002', 'Morning dairy crate GRN', 'Morning',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 5 HOUR)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0003', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', 'consumed',       -320.000000, 0.1400, '99999999-9999-4999-8999-999999991001', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 18 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0004', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0008', 'consumed',       -120.000000, 0.4200, '99999999-9999-4999-8999-999999991001', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 18 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0005', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0002', 'consumed',        -70.000000, 0.2500, '99999999-9999-4999-8999-999999991002', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 18 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0006', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', 'consumed',       -240.000000, 0.0640, '99999999-9999-4999-8999-999999991002', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 18 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0007', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0007', 'consumed',       -170.000000, 0.1400, '99999999-9999-4999-8999-999999991003', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0008', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0009', 'consumed',       -150.000000, 0.3400, '99999999-9999-4999-8999-999999991003', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0009', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0001', 'consumed',        -18.000000, 1.4500, '99999999-9999-4999-8999-999999991004', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0010', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0003', 'consumed',       -180.000000, 0.0640, '99999999-9999-4999-8999-999999991004', '22222222-2222-4222-8222-222222222004', 'auto KOT deduction',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 4 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0011', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0008', 'consumed',       -180.000000, 0.4200, '99999999-9999-4999-8999-999999991007', '22222222-2222-4222-8222-222222222005', 'auto KOT deduction',      'Dinner',    DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0012', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0004', 'consumed',       -200.000000, 0.2800, '99999999-9999-4999-8999-999999991009', '22222222-2222-4222-8222-222222222005', 'auto KOT deduction',      'Dinner',    DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0013', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0011', 'consumed',       -180.000000, 0.8500, '99999999-9999-4999-8999-999999991009', '22222222-2222-4222-8222-222222222005', 'Sample bar pour',         'Dinner',    DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 6 MINUTE)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0014', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0005', 'wastage',       -1200.000000, 0.0750, NULL,                                   '22222222-2222-4222-8222-222222222002', 'Over-fermented batch',    'Morning',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 3 HOUR)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0015', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0010', 'wastage',          -2.000000, 38.0000,NULL,                                   '22222222-2222-4222-8222-222222222002', 'End of morning stale',    'Morning',   DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 2 HOUR)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0016', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0004', 'handover_variance', -150.000000, 0.2800, NULL,                              '22222222-2222-4222-8222-222222222003', 'Bar shift handover',      'Afternoon', DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 HOUR)),
  ('cccccccc-cccc-4ccc-8ccc-cccccccc0017', '11111111-1111-4111-8111-111111111101', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaa0006', 'day_end_audit',   -50.000000, 0.7200, NULL,                                '22222222-2222-4222-8222-222222222002', 'Blind audit variance',    'Dinner',    DATE_SUB(UTC_TIMESTAMP(3), INTERVAL 1 DAY));

-- ─── 11. Bill & KOT Number Counters (continue cleanly after seeded numbers) ──

INSERT IGNORE INTO number_series (company_id, series_key, device_code, period_key, next_value) VALUES
  ('11111111-1111-4111-8111-111111111101', 'bill', '',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   18),
  ('11111111-1111-4111-8111-111111111101', 'bill_takeaway', '',
   CONCAT(IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1), '-', LPAD((IF(MONTH(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) >= 4, YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)), YEAR(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE)) - 1) + 1) MOD 100, 2, '0')),
   3),
  ('11111111-1111-4111-8111-111111111101', 'kot', '',
   DATE_FORMAT(DATE_ADD(UTC_TIMESTAMP(), INTERVAL 330 MINUTE), '%Y-%m-%d'),
   6);

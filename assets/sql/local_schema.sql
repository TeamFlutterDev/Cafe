-- RasaBhojan LOCAL database (MySQL 8.0+). Run once per restaurant by our team
-- with an admin account; the app then connects as a limited user.
-- Statements are separated by a line ending in ';' and are safe to re-run.
-- Every table has updated_at so devices can later pull only what changed.
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS schema_version (
  version     INT          NOT NULL,
  applied_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  note        VARCHAR(200) NULL,
  PRIMARY KEY (version)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS company_master (
  id                    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_code          VARCHAR(30)   NOT NULL,
  company_name          VARCHAR(200)  NOT NULL,
  address               TEXT          NULL,
  city                  VARCHAR(100)  NULL,
  state                 VARCHAR(100)  NULL,
  country               VARCHAR(100)  NULL DEFAULT 'India',
  phone                 VARCHAR(30)   NULL,
  email                 VARCHAR(190)  NULL,
  has_gst               TINYINT(1)    NOT NULL DEFAULT 0,
  gstin                 VARCHAR(20)   NULL,
  pan_number            VARCHAR(20)   NULL,
  has_table_management  TINYINT(1)    NOT NULL DEFAULT 1,
  has_item_variants     TINYINT(1)    NOT NULL DEFAULT 0,
  currency_code         VARCHAR(8)    NOT NULL DEFAULT 'INR',
  timezone              VARCHAR(64)   NOT NULL DEFAULT 'Asia/Kolkata',
  logo_url              VARCHAR(1024) NULL,
  is_active             TINYINT(1)    NOT NULL DEFAULT 1,
  is_verified           TINYINT(1)    NOT NULL DEFAULT 1,
  show_item_images      TINYINT(1)    NOT NULL DEFAULT 1,
  has_buffet_master     TINYINT(1)    NOT NULL DEFAULT 0,
  created_at            DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at            DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_company_code (company_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS company_hsn (
  id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  hsn_code    VARCHAR(20)   NOT NULL,
  description VARCHAR(255)  NULL,
  gst_rate    DECIMAL(5,2)  NOT NULL DEFAULT 0,
  cgst_rate   DECIMAL(5,2)  NOT NULL DEFAULT 0,
  sgst_rate   DECIMAL(5,2)  NOT NULL DEFAULT 0,
  igst_rate   DECIMAL(5,2)  NOT NULL DEFAULT 0,
  is_active   TINYINT(1)    NOT NULL DEFAULT 1,
  updated_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_hsn_company_code (company_id, hsn_code),
  CONSTRAINT fk_hsn_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS company_settings (
  id                         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id                 CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  bill_number_mode           VARCHAR(10)  NOT NULL DEFAULT 'common',
  bill_prefix                VARCHAR(10)  NULL,
  bill_digits                INT          NOT NULL DEFAULT 6,
  bill_separator             VARCHAR(2)   NOT NULL DEFAULT '/',
  bill_include_fy            TINYINT(1)   NOT NULL DEFAULT 1,
  takeaway_separate_series   TINYINT(1)   NOT NULL DEFAULT 0,
  takeaway_prefix            VARCHAR(10)  NOT NULL DEFAULT 'TA',
  kot_number_mode            VARCHAR(10)  NOT NULL DEFAULT 'common',
  kot_prefix                 VARCHAR(10)  NOT NULL DEFAULT 'K',
  kot_digits                 INT          NOT NULL DEFAULT 4,
  kot_separator              VARCHAR(2)   NOT NULL DEFAULT '-',
  kot_reset                  VARCHAR(10)  NOT NULL DEFAULT 'daily',
  waiter_mode                VARCHAR(20)  NOT NULL DEFAULT 'own_device',
  ask_pax                    TINYINT(1)   NOT NULL DEFAULT 1,
  discount_presets           JSON         NOT NULL,
  allow_custom_discount      TINYINT(1)   NOT NULL DEFAULT 1,
  max_discount_percent       DECIMAL(5,2) NOT NULL DEFAULT 15,
  cancel_reasons             JSON         NOT NULL,
  paid_table_visible_minutes INT          NOT NULL DEFAULT 3,
  item_timings_enabled       TINYINT(1)   NOT NULL DEFAULT 1,
  gst_type                   VARCHAR(12)  NOT NULL DEFAULT 'regular',
  prices_include_gst         TINYINT(1)   NOT NULL DEFAULT 0,
  round_off                  VARCHAR(12)  NOT NULL DEFAULT 'nearest_1',
  service_charge_percent     DECIMAL(5,2) NOT NULL DEFAULT 0,
  packing_charge             DECIMAL(10,2) NOT NULL DEFAULT 0,
  fssai_no                   VARCHAR(20)  NULL,
  payment_modes              JSON         NOT NULL,
  default_payment_mode       VARCHAR(10)  NOT NULL DEFAULT 'cash',
  upi_id                     VARCHAR(100) NULL,
  kot_late_minutes           INT          NOT NULL DEFAULT 15,
  business_day_cutoff        TIME         NOT NULL DEFAULT '04:00:00',
  timezone                   VARCHAR(64)  NOT NULL DEFAULT 'Asia/Kolkata',
  report_paper               VARCHAR(4)   NOT NULL DEFAULT 'A4',
  auto_lock_minutes          INT          NOT NULL DEFAULT 10,
  manager_approval           JSON         NOT NULL,
  offline_login_days         INT          NOT NULL DEFAULT 7,
  created_at                 DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at                 DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_settings_company (company_id),
  CONSTRAINT fk_settings_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS number_series (
  company_id   CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  series_key   VARCHAR(30)  NOT NULL,
  device_code  VARCHAR(10)  NOT NULL DEFAULT '',
  period_key   VARCHAR(30)  NOT NULL DEFAULT 'all',
  next_value   INT          NOT NULL DEFAULT 1,
  created_at   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (company_id, series_key, device_code, period_key),
  CONSTRAINT fk_series_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS printer (
  id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name        VARCHAR(100) NOT NULL,
  connection  VARCHAR(12)  NOT NULL DEFAULT 'lan',
  address     VARCHAR(190) NOT NULL DEFAULT '',
  port        INT          NOT NULL DEFAULT 9100,
  paper       VARCHAR(4)   NOT NULL DEFAULT '80',
  cut_paper   TINYINT(1)   NOT NULL DEFAULT 1,
  open_drawer TINYINT(1)   NOT NULL DEFAULT 0,
  beep        TINYINT(1)   NOT NULL DEFAULT 0,
  is_active   TINYINT(1)   NOT NULL DEFAULT 1,
  sort_order  INT          NOT NULL DEFAULT 0,
  created_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  KEY ix_printer_company (company_id, is_active, sort_order),
  CONSTRAINT chk_printer_connection CHECK (connection IN ('lan','usb','bluetooth','system')),
  CONSTRAINT fk_printer_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS company_print_config (
  id                     CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  print_gstin            TINYINT(1)  NOT NULL DEFAULT 1,
  print_hsn              TINYINT(1)  NOT NULL DEFAULT 0,
  print_qr_code          TINYINT(1)  NOT NULL DEFAULT 1,
  footer_text            TEXT        NULL,
  copies_bill            INT         NOT NULL DEFAULT 1,
  copies_kot             INT         NOT NULL DEFAULT 1,
  auto_print_kot         TINYINT(1)  NOT NULL DEFAULT 1,
  auto_print_bill        TINYINT(1)  NOT NULL DEFAULT 0,
  show_fssai             TINYINT(1)  NOT NULL DEFAULT 1,
  show_table             TINYINT(1)  NOT NULL DEFAULT 1,
  show_waiter            TINYINT(1)  NOT NULL DEFAULT 1,
  show_pax               TINYINT(1)  NOT NULL DEFAULT 1,
  show_tax_breakup       TINYINT(1)  NOT NULL DEFAULT 1,
  kot_big_table          TINYINT(1)  NOT NULL DEFAULT 1,
  kot_show_waiter        TINYINT(1)  NOT NULL DEFAULT 1,
  kot_notes_bold         TINYINT(1)  NOT NULL DEFAULT 1,
  kot_use_kitchen_name   TINYINT(1)  NOT NULL DEFAULT 1,
  print_cancel_slip      TINYINT(1)  NOT NULL DEFAULT 1,
  mark_duplicate_reprint TINYINT(1)  NOT NULL DEFAULT 1,
  kot_route_mode         VARCHAR(10) NOT NULL DEFAULT 'one',
  default_kot_printer_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  updated_at             DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_print_company (company_id),
  CONSTRAINT fk_print_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_print_default_printer FOREIGN KEY (default_kot_printer_id) REFERENCES printer (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS printer_route (
  company_id    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  category_key  VARCHAR(100) NOT NULL,
  printer_id    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  updated_at    DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (company_id, category_key),
  KEY ix_route_printer (printer_id),
  CONSTRAINT fk_route_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_route_printer FOREIGN KEY (printer_id) REFERENCES printer (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS user_profiles (
  id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id     CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  employee_code  VARCHAR(30)   NOT NULL,
  user_name      VARCHAR(120)  NOT NULL,
  username       VARCHAR(50)   NOT NULL,
  password_hash  VARCHAR(255)  NOT NULL,
  user_role      VARCHAR(20)   NOT NULL,
  mob_number     VARCHAR(30)   NULL,
  user_email     VARCHAR(190)  NULL,
  user_active    TINYINT(1)    NOT NULL DEFAULT 1,
  is_login       TINYINT(1)    NOT NULL DEFAULT 0,
  last_login     DATETIME(3)   NULL,
  avatar_url     VARCHAR(1024) NULL,
  pan_no         VARCHAR(20)   NULL,
  aadhaar_no     VARCHAR(20)   NULL,
  address        TEXT          NULL,
  dob            DATE          NULL,
  date_of_join   DATE          NULL,
  is_waiter      TINYINT(1)    NOT NULL DEFAULT 0,
  color_slot     SMALLINT      NULL,
  sort_order     INT           NOT NULL DEFAULT 0,
  created_at     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_user_username (username),
  UNIQUE KEY uq_user_company_empcode (company_id, employee_code),
  KEY ix_user_email (user_email),
  KEY ix_user_waiters (company_id, is_waiter, user_active, sort_order),
  CONSTRAINT chk_user_role CHECK (user_role IN ('owner','admin','manager','cashier','waiter','kitchen','staff')),
  CONSTRAINT fk_user_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS user_permission (
  id                  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  user_id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  can_view_dashboard  TINYINT(1) NOT NULL DEFAULT 0,
  can_create_bill     TINYINT(1) NOT NULL DEFAULT 1,
  can_edit_bill       TINYINT(1) NOT NULL DEFAULT 0,
  can_cancel_bill     TINYINT(1) NOT NULL DEFAULT 0,
  can_apply_discount  TINYINT(1) NOT NULL DEFAULT 0,
  can_manage_items    TINYINT(1) NOT NULL DEFAULT 0,
  can_manage_tables   TINYINT(1) NOT NULL DEFAULT 0,
  can_view_reports    TINYINT(1) NOT NULL DEFAULT 0,
  can_manage_users    TINYINT(1) NOT NULL DEFAULT 0,
  can_manage_settings TINYINT(1) NOT NULL DEFAULT 0,
  can_void_items      TINYINT(1) NOT NULL DEFAULT 0,
  can_manage_stock    TINYINT(1) NOT NULL DEFAULT 0,
  can_change_waiter   TINYINT(1) NOT NULL DEFAULT 1,
  can_give_discount   TINYINT(1) NOT NULL DEFAULT 1,
  can_cancel_items    TINYINT(1) NOT NULL DEFAULT 1,
  can_reprint         TINYINT(1) NOT NULL DEFAULT 1,
  updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_perm_user (user_id),
  CONSTRAINT fk_perm_user FOREIGN KEY (user_id) REFERENCES user_profiles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS user_preference (
  id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  user_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  ui_theme_type  VARCHAR(20) NOT NULL DEFAULT 'system',
  primary_color  VARCHAR(20) NULL DEFAULT '#000000',
  accent_color   VARCHAR(20) NULL DEFAULT '#2563EB',
  font_size      VARCHAR(20) NOT NULL DEFAULT 'medium',
  layout_mode    VARCHAR(20) NOT NULL DEFAULT 'compact',
  dark_mode      TINYINT(1)  NOT NULL DEFAULT 0,
  chosen_at      DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_pref_user (user_id),
  CONSTRAINT fk_pref_user FOREIGN KEY (user_id) REFERENCES user_profiles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS item_category (
  id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name        VARCHAR(100) NOT NULL,
  color       VARCHAR(20)  NULL,
  sort_order  INT          NOT NULL DEFAULT 0,
  is_active   TINYINT(1)   NOT NULL DEFAULT 1,
  created_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_item_category_name (company_id, name),
  KEY ix_item_category_list (company_id, is_active, sort_order),
  CONSTRAINT fk_item_category_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS table_section (
  id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name        VARCHAR(100) NOT NULL,
  sort_order  INT          NOT NULL DEFAULT 0,
  is_active   TINYINT(1)   NOT NULL DEFAULT 1,
  created_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_table_section_name (company_id, name),
  KEY ix_table_section_list (company_id, is_active, sort_order),
  CONSTRAINT fk_table_section_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS menu_session (
  id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name        VARCHAR(100) NOT NULL,
  start_time  TIME         NOT NULL,
  end_time    TIME         NOT NULL,
  days_mask   INT          NOT NULL DEFAULT 127,
  color       VARCHAR(20)  NULL,
  sort_order  INT          NOT NULL DEFAULT 0,
  is_active   TINYINT(1)   NOT NULL DEFAULT 1,
  created_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_menu_session_name (company_id, name),
  KEY ix_menu_session_list (company_id, is_active, sort_order),
  CONSTRAINT chk_menu_session_times CHECK (start_time <> end_time),
  CONSTRAINT chk_menu_session_days CHECK (days_mask BETWEEN 1 AND 127),
  CONSTRAINT fk_menu_session_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS buffet_session (
  id                 CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name               VARCHAR(100)  NOT NULL,
  start_time         TIME          NOT NULL,
  end_time           TIME          NOT NULL,
  rate_per_person    DECIMAL(10,2) NOT NULL DEFAULT 0,
  weekend_adult_rate DECIMAL(10,2) NOT NULL DEFAULT 0,
  child_rate         DECIMAL(10,2) NOT NULL DEFAULT 0,
  weekend_child_rate DECIMAL(10,2) NOT NULL DEFAULT 0,
  kids_under_5_free  TINYINT(1)    NOT NULL DEFAULT 1,
  group_buy_paid     INT           NOT NULL DEFAULT 0,
  group_free_count   INT           NOT NULL DEFAULT 0,
  gst_rate           DECIMAL(5,2)  NOT NULL DEFAULT 5,
  days_mask          INT           NOT NULL DEFAULT 127,
  color              VARCHAR(20)   NULL,
  sort_order         INT           NOT NULL DEFAULT 0,
  is_active          TINYINT(1)    NOT NULL DEFAULT 1,
  created_at         DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at         DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_buffet_session_name (company_id, name),
  KEY ix_buffet_session_list (company_id, is_active, sort_order),
  CONSTRAINT chk_buffet_session_times CHECK (start_time <> end_time),
  CONSTRAINT chk_buffet_session_days CHECK (days_mask BETWEEN 1 AND 127),
  CONSTRAINT fk_buffet_session_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS table_master (
  id                  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  table_number        VARCHAR(30)  NOT NULL,
  section             VARCHAR(60)  NULL DEFAULT 'Main',
  section_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  allocated_waiter_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  sort_order          INT          NOT NULL DEFAULT 0,
  seating_capacity    INT          NOT NULL DEFAULT 4,
  qr_code             TEXT         NULL,
  is_active           TINYINT(1)   NOT NULL DEFAULT 1,
  updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_table_company_number (company_id, table_number),
  KEY ix_table_waiter (company_id, allocated_waiter_id),
  CONSTRAINT fk_table_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_table_section FOREIGN KEY (section_id) REFERENCES table_section (id) ON DELETE SET NULL,
  CONSTRAINT fk_table_waiter  FOREIGN KEY (allocated_waiter_id) REFERENCES user_profiles (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS table_session (
  id              CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  table_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  opened_by       CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id      CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  waiter_id       CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  waiter_name     VARCHAR(120) NULL,
  opened_at       DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  closed_at       DATETIME(3)  NULL,
  status          VARCHAR(10)  NOT NULL DEFAULT 'open',
  total_pax       INT          NOT NULL DEFAULT 1,
  updated_at      DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  open_table_key  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin GENERATED ALWAYS AS (IF(status = 'open', table_id, NULL)) VIRTUAL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_session_one_open_per_table (open_table_key),
  KEY ix_session_table_status (table_id, status),
  KEY ix_session_company_status (company_id, status),
  CONSTRAINT chk_session_status CHECK (status IN ('open','billed','closed')),
  CONSTRAINT fk_session_table   FOREIGN KEY (table_id)   REFERENCES table_master (id),
  CONSTRAINT fk_session_opener  FOREIGN KEY (opened_by)  REFERENCES user_profiles (id),
  CONSTRAINT fk_session_company FOREIGN KEY (company_id) REFERENCES company_master (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS table_cover (
  id                CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  table_session_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  cover_number      INT          NOT NULL,
  label             VARCHAR(100) NULL,
  pax               INT          NULL DEFAULT 1,
  status            VARCHAR(10)  NOT NULL DEFAULT 'active',
  created_at        DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at        DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_cover_session_number (table_session_id, cover_number),
  KEY ix_cover_company (company_id),
  CONSTRAINT chk_cover_status CHECK (status IN ('active','billed','merged')),
  CONSTRAINT fk_cover_session FOREIGN KEY (table_session_id) REFERENCES table_session (id) ON DELETE CASCADE,
  CONSTRAINT fk_cover_company FOREIGN KEY (company_id)       REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS item_master (
  id                   CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id           CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  category_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  hsn_id               CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  item_code            VARCHAR(40)   NOT NULL,
  item_name            VARCHAR(200)  NOT NULL,
  description          TEXT          NULL,
  unit_of_measure      VARCHAR(20)   NOT NULL DEFAULT 'PCS',
  base_rate            DECIMAL(10,2) NOT NULL DEFAULT 0,
  has_variants         TINYINT(1)    NOT NULL DEFAULT 0,
  is_taxable           TINYINT(1)    NOT NULL DEFAULT 1,
  is_active            TINYINT(1)    NOT NULL DEFAULT 1,
  image_url            VARCHAR(1024) NULL,
  display_order        INT           NOT NULL DEFAULT 0,
  inclusive_rate       DECIMAL(10,2) NOT NULL DEFAULT 0,
  is_rate_inclusive    TINYINT(1)    NOT NULL DEFAULT 0,
  section_label        VARCHAR(100)  NULL,
  color_tag            VARCHAR(30)   NULL,
  food_type            VARCHAR(20)   NOT NULL DEFAULT 'veg',
  default_variant_id   CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  short_name           VARCHAR(100)  NULL,
  local_name           VARCHAR(200)  NULL,
  search_keywords      TEXT          NULL,
  print_name           VARCHAR(200)  NULL,
  kitchen_name         VARCHAR(200)  NULL,
  badge                VARCHAR(50)   NULL,
  is_featured          TINYINT(1)    NOT NULL DEFAULT 0,
  is_recommended       TINYINT(1)    NOT NULL DEFAULT 0,
  preparation_time     SMALLINT      NULL,
  barcode              VARCHAR(100)  NULL,
  sku                  VARCHAR(100)  NULL,
  stock_enabled        TINYINT(1)    NOT NULL DEFAULT 0,
  unlimited_stock      TINYINT(1)    NOT NULL DEFAULT 1,
  packing_charge       DECIMAL(10,2) NOT NULL DEFAULT 0,
  service_charge       DECIMAL(10,2) NOT NULL DEFAULT 0,
  online_visible       TINYINT(1)    NOT NULL DEFAULT 1,
  qr_visible           TINYINT(1)    NOT NULL DEFAULT 1,
  self_order_visible   TINYINT(1)    NOT NULL DEFAULT 1,
  dine_in_available    TINYINT(1)    NOT NULL DEFAULT 1,
  takeaway_available   TINYINT(1)    NOT NULL DEFAULT 1,
  delivery_available   TINYINT(1)    NOT NULL DEFAULT 1,
  created_at           DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at           DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  updated_by           CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  sync_version         INT           NOT NULL DEFAULT 0,
  PRIMARY KEY (id),
  UNIQUE KEY uq_item_company_code (company_id, item_code),
  KEY ix_item_company_active (company_id, is_active, display_order),
  KEY ix_item_category (category_id),
  CONSTRAINT fk_item_company  FOREIGN KEY (company_id)  REFERENCES company_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_item_hsn      FOREIGN KEY (hsn_id)      REFERENCES company_hsn (id) ON DELETE SET NULL,
  CONSTRAINT fk_item_category FOREIGN KEY (category_id) REFERENCES item_category (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS item_variant (
  id                   CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  item_id              CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  variant_name         VARCHAR(200)  NOT NULL,
  base_rate            DECIMAL(10,2) NOT NULL DEFAULT 0,
  is_active            TINYINT(1)    NOT NULL DEFAULT 1,
  image_url            VARCHAR(1024) NULL,
  hsn_id               CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  inclusive_rate       DECIMAL(10,2) NOT NULL DEFAULT 0,
  is_rate_inclusive    TINYINT(1)    NOT NULL DEFAULT 0,
  description          TEXT          NULL,
  display_order        INT           NOT NULL DEFAULT 0,
  is_available         TINYINT(1)    NOT NULL DEFAULT 1,
  is_default           TINYINT(1)    NOT NULL DEFAULT 0,
  food_type            VARCHAR(20)   NOT NULL DEFAULT 'veg',
  short_name           VARCHAR(100)  NULL,
  local_name           VARCHAR(200)  NULL,
  search_keywords      TEXT          NULL,
  print_name           VARCHAR(200)  NULL,
  kitchen_name         VARCHAR(200)  NULL,
  badge                VARCHAR(50)   NULL,
  is_featured          TINYINT(1)    NOT NULL DEFAULT 0,
  is_recommended       TINYINT(1)    NOT NULL DEFAULT 0,
  preparation_time     SMALLINT      NULL,
  barcode              VARCHAR(100)  NULL,
  sku                  VARCHAR(100)  NULL,
  stock_enabled        TINYINT(1)    NOT NULL DEFAULT 0,
  unlimited_stock      TINYINT(1)    NOT NULL DEFAULT 1,
  packing_charge       DECIMAL(10,2) NOT NULL DEFAULT 0,
  service_charge       DECIMAL(10,2) NOT NULL DEFAULT 0,
  online_visible       TINYINT(1)    NOT NULL DEFAULT 1,
  qr_visible           TINYINT(1)    NOT NULL DEFAULT 1,
  self_order_visible   TINYINT(1)    NOT NULL DEFAULT 1,
  dine_in_available    TINYINT(1)    NOT NULL DEFAULT 1,
  takeaway_available   TINYINT(1)    NOT NULL DEFAULT 1,
  delivery_available   TINYINT(1)    NOT NULL DEFAULT 1,
  updated_at           DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  updated_by           CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  sync_version         INT           NOT NULL DEFAULT 0,
  default_key          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin GENERATED ALWAYS AS (IF(is_default = 1, item_id, NULL)) VIRTUAL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_variant_one_default (default_key),
  UNIQUE KEY uq_variant_item_name (item_id, variant_name),
  KEY ix_variant_item_order (item_id, display_order, variant_name),
  KEY ix_variant_barcode (barcode),
  CONSTRAINT fk_variant_item FOREIGN KEY (item_id) REFERENCES item_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_variant_hsn  FOREIGN KEY (hsn_id)  REFERENCES company_hsn (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS item_menu_session (
  item_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  menu_session_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id       CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  updated_at       DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (item_id, menu_session_id),
  KEY ix_ims_session (menu_session_id),
  KEY ix_ims_company (company_id),
  CONSTRAINT fk_ims_item    FOREIGN KEY (item_id)         REFERENCES item_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_ims_session FOREIGN KEY (menu_session_id) REFERENCES menu_session (id) ON DELETE CASCADE,
  CONSTRAINT fk_ims_company FOREIGN KEY (company_id)      REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS bill_master (
  id                CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  table_session_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  cover_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  billed_by         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  bill_number       VARCHAR(60)   NOT NULL,
  bill_type         VARCHAR(10)   NOT NULL DEFAULT 'dine_in',
  bill_date         DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  subtotal          DECIMAL(12,2) NOT NULL DEFAULT 0,
  discount_amount   DECIMAL(12,2) NOT NULL DEFAULT 0,
  discount_type     VARCHAR(10)   NULL,
  discount_value    DECIMAL(12,2) NULL,
  taxable_amount    DECIMAL(12,2) NOT NULL DEFAULT 0,
  cgst_amount       DECIMAL(12,2) NOT NULL DEFAULT 0,
  sgst_amount       DECIMAL(12,2) NOT NULL DEFAULT 0,
  igst_amount       DECIMAL(12,2) NOT NULL DEFAULT 0,
  round_off         DECIMAL(12,2) NOT NULL DEFAULT 0,
  total_amount      DECIMAL(12,2) NOT NULL DEFAULT 0,
  net_sales         DECIMAL(12,2) NULL,
  amount_paid       DECIMAL(12,2) NOT NULL DEFAULT 0,
  change_amount     DECIMAL(12,2) NOT NULL DEFAULT 0,
  payment_mode      VARCHAR(10)   NOT NULL DEFAULT 'cash',
  payment_ref       VARCHAR(100)  NULL,
  status            VARCHAR(10)   NOT NULL DEFAULT 'open',
  notes             TEXT          NULL,
  is_printed        TINYINT(1)    NOT NULL DEFAULT 0,
  printed_at        DATETIME(3)   NULL,
  print_count       INT           NOT NULL DEFAULT 0,
  table_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  table_name        VARCHAR(60)   NULL,
  pax               INT           NULL,
  cover_count       INT           NULL,
  settlement_no     VARCHAR(60)   NULL,
  waiter_id         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  waiter_name       VARCHAR(120)  NULL,
  fy                VARCHAR(10)   NULL,
  business_date     DATE          NULL,
  created_at        DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at        DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  open_cover_key    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin GENERATED ALWAYS AS (IF(status = 'open', cover_id, NULL)) VIRTUAL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_bill_company_number (company_id, bill_number),
  UNIQUE KEY uq_bill_one_open_per_cover (open_cover_key),
  KEY ix_bill_company_date   (company_id, bill_date),
  KEY ix_bill_company_status (company_id, status, bill_date),
  KEY ix_bill_session        (table_session_id, status),
  KEY ix_bill_cover          (cover_id),
  KEY ix_bill_bdate          (company_id, business_date),
  KEY ix_bill_waiter         (company_id, waiter_id, business_date),
  KEY ix_bill_settlement     (company_id, settlement_no),
  CONSTRAINT chk_bill_type   CHECK (bill_type IN ('dine_in','takeaway','delivery')),
  CONSTRAINT chk_bill_disc   CHECK (discount_type IS NULL OR discount_type IN ('percent','flat','PERCENT','FLAT','none')),
  CONSTRAINT chk_bill_pay    CHECK (payment_mode IN ('cash','card','upi','split')),
  CONSTRAINT chk_bill_status CHECK (status IN ('open','paid','cancelled')),
  CONSTRAINT fk_bill_company FOREIGN KEY (company_id)       REFERENCES company_master (id),
  CONSTRAINT fk_bill_user    FOREIGN KEY (billed_by)        REFERENCES user_profiles (id),
  CONSTRAINT fk_bill_session FOREIGN KEY (table_session_id) REFERENCES table_session (id),
  CONSTRAINT fk_bill_cover   FOREIGN KEY (cover_id)         REFERENCES table_cover (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS bill_item (
  id                  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  bill_id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  item_id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  variant_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  item_name_snapshot  VARCHAR(255)  NOT NULL,
  rate_snapshot       DECIMAL(10,2) NOT NULL,
  qty                 DECIMAL(8,3)  NOT NULL DEFAULT 1,
  gross_amount        DECIMAL(12,2) NOT NULL DEFAULT 0,
  discount_amount     DECIMAL(12,2) NOT NULL DEFAULT 0,
  hsn_code_snapshot   VARCHAR(20)   NULL,
  gst_rate_snapshot   DECIMAL(5,2)  NOT NULL DEFAULT 0,
  cgst_amount         DECIMAL(12,2) NOT NULL DEFAULT 0,
  sgst_amount         DECIMAL(12,2) NOT NULL DEFAULT 0,
  igst_amount         DECIMAL(12,2) NOT NULL DEFAULT 0,
  net_amount          DECIMAL(12,2) NOT NULL DEFAULT 0,
  notes               TEXT          NULL,
  kot_status          VARCHAR(10)   NOT NULL DEFAULT 'pending',
  kot_printed_at      DATETIME(3)   NULL,
  menu_session_id     CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  out_of_time         TINYINT(1)    NOT NULL DEFAULT 0,
  updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  KEY ix_bi_bill (bill_id),
  KEY ix_bi_item (item_id),
  KEY ix_bi_variant (variant_id),
  CONSTRAINT fk_bi_bill    FOREIGN KEY (bill_id)    REFERENCES bill_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_bi_item    FOREIGN KEY (item_id)    REFERENCES item_master (id) ON DELETE SET NULL,
  CONSTRAINT fk_bi_variant FOREIGN KEY (variant_id) REFERENCES item_variant (id) ON DELETE SET NULL,
  CONSTRAINT fk_bi_session FOREIGN KEY (menu_session_id) REFERENCES menu_session (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS bill_cover (
  id              CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  bill_id         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  cover_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  cover_number    INT           NOT NULL,
  pax             INT           NOT NULL DEFAULT 1,
  cover_subtotal  DECIMAL(12,2) NOT NULL DEFAULT 0,
  created_at      DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at      DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_bill_cover (bill_id, cover_id),
  KEY ix_bc_cover (cover_id),
  CONSTRAINT fk_bc_bill  FOREIGN KEY (bill_id)  REFERENCES bill_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_bc_cover FOREIGN KEY (cover_id) REFERENCES table_cover (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS kot_master (
  id                CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  bill_id           CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  table_session_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  cover_id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  kot_number        VARCHAR(60)  NOT NULL,
  kind              VARCHAR(10)  NOT NULL DEFAULT 'order',
  cancel_reason     TEXT         NULL,
  status            VARCHAR(15)  NOT NULL DEFAULT 'pending',
  is_printed        TINYINT(1)   NOT NULL DEFAULT 0,
  seen_at           DATETIME(3)  NULL,
  waiter_id         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  entered_by        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  created_by        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  created_at        DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at        DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  KEY ix_kot_company_number (company_id, kot_number),
  KEY ix_kot_kitchen (company_id, status, created_at),
  KEY ix_kot_bill (bill_id),
  KEY ix_kot_session (table_session_id),
  KEY ix_kot_cover (cover_id),
  CONSTRAINT chk_kot_status CHECK (status IN ('pending','in_progress','done','cancelled')),
  CONSTRAINT chk_kot_kind   CHECK (kind IN ('order','cancel')),
  CONSTRAINT fk_kot_bill    FOREIGN KEY (bill_id)          REFERENCES bill_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_kot_company FOREIGN KEY (company_id)       REFERENCES company_master (id),
  CONSTRAINT fk_kot_session FOREIGN KEY (table_session_id) REFERENCES table_session (id),
  CONSTRAINT fk_kot_user    FOREIGN KEY (created_by)       REFERENCES user_profiles (id),
  CONSTRAINT fk_kot_cover   FOREIGN KEY (cover_id)         REFERENCES table_cover (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS kot_item (
  id                  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  kot_id              CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  bill_item_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  item_name_snapshot  VARCHAR(255) NULL,
  qty                 DECIMAL(8,3) NOT NULL DEFAULT 1,
  notes               TEXT         NULL,
  status              VARCHAR(15)  NOT NULL DEFAULT 'pending',
  updated_at          DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  KEY ix_ki_kot (kot_id),
  KEY ix_ki_bill_item (bill_item_id),
  CONSTRAINT chk_ki_status CHECK (status IN ('pending','in_progress','done','void','cancelled')),
  CONSTRAINT fk_ki_kot       FOREIGN KEY (kot_id)       REFERENCES kot_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_ki_bill_item FOREIGN KEY (bill_item_id) REFERENCES bill_item (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS raw_material (
  id             CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id     CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name           VARCHAR(150)  NOT NULL,
  unit           VARCHAR(20)   NOT NULL DEFAULT 'unit',
  opening_stock  DECIMAL(14,3) NOT NULL DEFAULT 0,
  reorder_level  DECIMAL(14,3) NOT NULL DEFAULT 0,
  cost_per_unit  DECIMAL(12,4) NOT NULL DEFAULT 0,
  category       VARCHAR(60)   NOT NULL DEFAULT 'General',
  storage_zone   VARCHAR(60)   NOT NULL DEFAULT 'Main Store',
  pack_unit      VARCHAR(30)   NOT NULL DEFAULT 'unit',
  pack_size      DECIMAL(14,3) NOT NULL DEFAULT 1,
  par_level      DECIMAL(14,3) NOT NULL DEFAULT 0,
  supplier_name  VARCHAR(150)  NULL,
  expiry_days    INT           NULL,
  is_active      TINYINT(1)    NOT NULL DEFAULT 1,
  created_at     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at     DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  KEY ix_rm_company (company_id, is_active, name),
  CONSTRAINT fk_rm_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS variant_recipe (
  id               CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  item_variant_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  raw_material_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  qty_per_unit     DECIMAL(12,4) NOT NULL DEFAULT 0,
  updated_at       DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_recipe_variant_material (item_variant_id, raw_material_id),
  KEY ix_recipe_material (raw_material_id),
  CONSTRAINT fk_recipe_variant  FOREIGN KEY (item_variant_id) REFERENCES item_variant (id) ON DELETE CASCADE,
  CONSTRAINT fk_recipe_material FOREIGN KEY (raw_material_id) REFERENCES raw_material (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS stock_ledger (
  id               CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id       CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  raw_material_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  movement_type    VARCHAR(20)   NOT NULL DEFAULT 'adjustment',
  qty              DECIMAL(16,6) NOT NULL,
  unit_cost        DECIMAL(12,4) NULL,
  kot_item_id      CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  staff_id         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  note             TEXT          NULL,
  shift_label      VARCHAR(50)   NULL,
  created_at       DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  KEY ix_ledger_material_qty (raw_material_id, qty),
  KEY ix_ledger_company_type_time (company_id, movement_type, created_at),
  KEY ix_ledger_kot_item (kot_item_id),
  CONSTRAINT fk_ledger_company  FOREIGN KEY (company_id)      REFERENCES company_master (id) ON DELETE CASCADE,
  CONSTRAINT fk_ledger_material FOREIGN KEY (raw_material_id) REFERENCES raw_material (id) ON DELETE CASCADE,
  CONSTRAINT fk_ledger_kot_item FOREIGN KEY (kot_item_id)     REFERENCES kot_item (id) ON DELETE SET NULL,
  CONSTRAINT fk_ledger_staff    FOREIGN KEY (staff_id)        REFERENCES user_profiles (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS devices (
  id            CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  name          VARCHAR(100) NOT NULL,
  platform      VARCHAR(20)  NOT NULL DEFAULT 'unknown',
  device_code   VARCHAR(10)  NOT NULL,
  app_version   VARCHAR(30)  NULL,
  last_seen_at  DATETIME(3)  NULL,
  created_at    DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at    DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_device_code (company_id, device_code),
  CONSTRAINT fk_device_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE OR REPLACE VIEW v_current_stock AS
SELECT
  rm.id, rm.company_id, rm.name, rm.unit, rm.opening_stock, rm.reorder_level,
  rm.cost_per_unit, rm.category, rm.storage_zone, rm.pack_unit, rm.pack_size,
  rm.par_level, rm.supplier_name, rm.expiry_days,
  rm.opening_stock + COALESCE((SELECT SUM(sl.qty) FROM stock_ledger sl WHERE sl.raw_material_id = rm.id), 0) AS current_stock,
  (rm.opening_stock + COALESCE((SELECT SUM(sl.qty) FROM stock_ledger sl WHERE sl.raw_material_id = rm.id), 0)) <= rm.reorder_level AS is_low_stock
FROM raw_material rm
WHERE rm.is_active = 1;

CREATE OR REPLACE VIEW v_staff_consumption AS
SELECT
  sl.staff_id, up.user_name AS staff_name, rm.id AS raw_material_id,
  rm.name AS raw_material_name, rm.unit, rm.company_id,
  SUM(-sl.qty) AS total_consumed
FROM stock_ledger sl
JOIN raw_material rm ON rm.id = sl.raw_material_id
LEFT JOIN user_profiles up ON up.id = sl.staff_id
WHERE sl.movement_type = 'consumed'
GROUP BY sl.staff_id, up.user_name, rm.id, rm.name, rm.unit, rm.company_id;

-- ─── Roles and per-user access (schema version 2) ─────────────────────────

CREATE TABLE IF NOT EXISTS access_role (
  company_id   CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  role_key     VARCHAR(40)  NOT NULL,
  role_name    VARCHAR(60)  NOT NULL,
  note         VARCHAR(200) NULL,
  base_role    VARCHAR(20)  NOT NULL,
  permissions  JSON         NOT NULL,
  updated_at   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (company_id, role_key),
  CONSTRAINT fk_access_role_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS user_access (
  user_id     CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  role_key    VARCHAR(40) NULL,
  overrides   JSON        NOT NULL,
  updated_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id),
  CONSTRAINT fk_user_access_user FOREIGN KEY (user_id) REFERENCES user_profiles (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS device_sync_status (
  device_id     CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  waiting_count INT          NOT NULL DEFAULT 0,
  failed_count  INT          NOT NULL DEFAULT 0,
  last_push_at  DATETIME(3)  NULL,
  last_pull_at  DATETIME(3)  NULL,
  updated_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (device_id),
  KEY ix_dss_company (company_id),
  CONSTRAINT fk_dss_device  FOREIGN KEY (device_id)  REFERENCES devices (id) ON DELETE CASCADE,
  CONSTRAINT fk_dss_company FOREIGN KEY (company_id) REFERENCES company_master (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS media (
  id          CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  company_id  CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
  owner_type  VARCHAR(20)  NOT NULL,
  owner_id    CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  hash        VARCHAR(64)  NOT NULL,
  mime        VARCHAR(64)  NOT NULL,
  bytes_len   INT          NOT NULL,
  data_b64    MEDIUMTEXT   NOT NULL,
  updated_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (id),
  UNIQUE KEY uq_media_owner (owner_type, owner_id),
  KEY ix_media_company_updated (company_id, updated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO schema_version (version, note) VALUES (1, 'Step 10: first local schema');
INSERT IGNORE INTO schema_version (version, note) VALUES (2, 'Roles and per-user access');
INSERT IGNORE INTO schema_version (version, note) VALUES (3, 'Media uploads and cancel KOT item snapshots');
INSERT IGNORE INTO schema_version (version, note) VALUES (4, 'Allow daily/FY KOT number resets');

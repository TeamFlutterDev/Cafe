-- ============================================================
-- RasaBhojan — Inventory / Stock module migration (Closed-Loop Flow)
-- Adapted to the live schema:
--   • kot_item has NO item_variant_id → variant resolved via
--     kot_item.bill_item_id → bill_item.variant_id
--   • staff + company resolved via kot_item.kot_id → kot_master
--   • user display name column is user_profiles.user_name
--   • Includes dual-unit pack conversions, par/reorder thresholds,
--     KOT void reversal trigger, and full ledger support.
-- Idempotent: safe to re-run.
-- ============================================================

create extension if not exists pgcrypto;

-- ─── RAW MATERIAL ───────────────────────────────────────────
create table if not exists raw_material (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references company_master(id) on delete cascade,
  name          text not null,
  unit          text not null default 'unit',
  opening_stock numeric not null default 0,
  reorder_level numeric not null default 0,
  cost_per_unit numeric not null default 0,
  category      text not null default 'General',
  storage_zone  text not null default 'Main Store',
  pack_unit     text not null default 'unit',
  pack_size     numeric not null default 1,
  par_level     numeric not null default 0,
  supplier_name text,
  expiry_days   integer,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now()
);
alter table raw_material add column if not exists category text not null default 'General';
alter table raw_material add column if not exists storage_zone text not null default 'Main Store';
alter table raw_material add column if not exists pack_unit text not null default 'unit';
alter table raw_material add column if not exists pack_size numeric not null default 1;
alter table raw_material add column if not exists par_level numeric not null default 0;
alter table raw_material add column if not exists supplier_name text;
alter table raw_material add column if not exists expiry_days integer;
create index if not exists idx_raw_material_company on raw_material(company_id);

-- ─── VARIANT RECIPE (BOM) ───────────────────────────────────
create table if not exists variant_recipe (
  id              uuid primary key default gen_random_uuid(),
  item_variant_id uuid not null references item_variant(id) on delete cascade,
  raw_material_id uuid not null references raw_material(id) on delete cascade,
  qty_per_unit    numeric not null default 0,
  unique (item_variant_id, raw_material_id)
);
create index if not exists idx_variant_recipe_variant on variant_recipe(item_variant_id);
create index if not exists idx_variant_recipe_material on variant_recipe(raw_material_id);

-- ─── STOCK LEDGER ───────────────────────────────────────────
create table if not exists stock_ledger (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references company_master(id) on delete cascade,
  raw_material_id uuid not null references raw_material(id) on delete cascade,
  movement_type   text not null default 'adjustment',
  qty             numeric not null,
  unit_cost       numeric,
  kot_item_id     uuid references kot_item(id) on delete set null,
  staff_id        uuid references user_profiles(id) on delete set null,
  note            text,
  shift_label     text,
  created_at      timestamptz not null default now()
);
alter table stock_ledger add column if not exists unit_cost numeric;
create index if not exists idx_stock_ledger_company on stock_ledger(company_id);
create index if not exists idx_stock_ledger_material on stock_ledger(raw_material_id);
create index if not exists idx_stock_ledger_staff on stock_ledger(staff_id);
create index if not exists idx_stock_ledger_created on stock_ledger(created_at);

-- ─── AUTO-DEDUCT TRIGGER ────────────────────────────────────
-- On every new kot_item, deduct each recipe ingredient of the sold variant.
create or replace function deduct_stock_on_kot()
returns trigger
language plpgsql
security definer
as $$
declare
  v_variant_id uuid;
  v_company_id uuid;
  v_staff_id   uuid;
begin
  -- Resolve the sold variant from the linked bill_item.
  select bi.variant_id into v_variant_id
  from bill_item bi where bi.id = NEW.bill_item_id;

  -- Resolve company + staff from the parent KOT.
  select km.company_id, km.created_by into v_company_id, v_staff_id
  from kot_master km where km.id = NEW.kot_id;

  if v_variant_id is null or v_company_id is null then
    return NEW;
  end if;

  insert into stock_ledger (
    company_id, raw_material_id, movement_type, qty, unit_cost, kot_item_id, staff_id, note
  )
  select
    v_company_id,
    vr.raw_material_id,
    'consumed',
    -(vr.qty_per_unit * coalesce(NEW.qty, 0)),
    rm.cost_per_unit,
    NEW.id,
    v_staff_id,
    'auto KOT deduction'
  from variant_recipe vr
  join raw_material rm on rm.id = vr.raw_material_id
  where vr.item_variant_id = v_variant_id;

  return NEW;
end;
$$;

drop trigger if exists trg_deduct_stock on kot_item;
create trigger trg_deduct_stock
  after insert on kot_item
  for each row execute function deduct_stock_on_kot();

-- ─── VOID / CANCEL REVERSAL TRIGGER ─────────────────────────
-- When a kot_item is cancelled before prep, return the deducted stock.
create or replace function reverse_stock_on_kot_void()
returns trigger
language plpgsql
security definer
as $$
declare
  v_variant_id uuid;
  v_company_id uuid;
  v_staff_id   uuid;
begin
  if (TG_OP = 'UPDATE' and NEW.status = 'cancelled' and coalesce(OLD.status, '') <> 'cancelled') then
    select bi.variant_id into v_variant_id
    from bill_item bi where bi.id = NEW.bill_item_id;

    select km.company_id, km.created_by into v_company_id, v_staff_id
    from kot_master km where km.id = NEW.kot_id;

    if v_variant_id is not null and v_company_id is not null then
      insert into stock_ledger (
        company_id, raw_material_id, movement_type, qty, unit_cost, kot_item_id, staff_id, note
      )
      select
        v_company_id,
        vr.raw_material_id,
        'void_reversal',
        (vr.qty_per_unit * coalesce(NEW.qty, 0)),
        rm.cost_per_unit,
        NEW.id,
        v_staff_id,
        'KOT void reversal'
      from variant_recipe vr
      join raw_material rm on rm.id = vr.raw_material_id
      where vr.item_variant_id = v_variant_id;
    end if;
  end if;
  return NEW;
end;
$$;

drop trigger if exists trg_reverse_stock_on_kot_void on kot_item;
create trigger trg_reverse_stock_on_kot_void
  after update of status on kot_item
  for each row execute function reverse_stock_on_kot_void();

-- ─── VIEW: CURRENT STOCK ────────────────────────────────────
create or replace view v_current_stock as
select
  rm.id,
  rm.company_id,
  rm.name,
  rm.unit,
  rm.opening_stock,
  rm.reorder_level,
  rm.cost_per_unit,
  rm.category,
  rm.storage_zone,
  rm.pack_unit,
  rm.pack_size,
  rm.par_level,
  rm.supplier_name,
  rm.expiry_days,
  rm.opening_stock + coalesce((
    select sum(sl.qty) from stock_ledger sl where sl.raw_material_id = rm.id
  ), 0) as current_stock,
  (rm.opening_stock + coalesce((
    select sum(sl.qty) from stock_ledger sl where sl.raw_material_id = rm.id
  ), 0)) <= rm.reorder_level as is_low_stock
from raw_material rm
where rm.is_active = true;

-- ─── VIEW: STAFF CONSUMPTION (all-time aggregate) ───────────
create or replace view v_staff_consumption as
select
  sl.staff_id,
  up.user_name as staff_name,
  rm.id        as raw_material_id,
  rm.name      as raw_material_name,
  rm.unit,
  rm.company_id,
  sum(-sl.qty) as total_consumed
from stock_ledger sl
join raw_material rm on rm.id = sl.raw_material_id
left join user_profiles up on up.id = sl.staff_id
where sl.movement_type = 'consumed'
group by sl.staff_id, up.user_name, rm.id, rm.name, rm.unit, rm.company_id;

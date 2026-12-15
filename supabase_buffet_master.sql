-- ============================================================
-- Buffet Master Migration (Company Flag + Session Rates)
-- Safe to re-run (idempotent).
-- ============================================================

alter table public.company_master
  add column if not exists has_buffet_master boolean not null default false;

create table if not exists public.buffet_session (
  id                         uuid primary key default gen_random_uuid(),
  company_id                 uuid not null references public.company_master(id) on delete cascade,
  name                       text not null,
  diet_mode                  text not null default 'both',
  start_time                 time not null,
  end_time                   time not null,
  rate_per_person            decimal(10,2) not null default 0,
  weekend_adult_rate         decimal(10,2) not null default 0,
  child_rate                 decimal(10,2) not null default 0,
  weekend_child_rate         decimal(10,2) not null default 0,
  non_veg_adult_rate         decimal(10,2) not null default 0,
  weekend_non_veg_adult_rate decimal(10,2) not null default 0,
  non_veg_child_rate         decimal(10,2) not null default 0,
  weekend_non_veg_child_rate decimal(10,2) not null default 0,
  kids_under_5_free          boolean not null default true,
  group_buy_paid             integer not null default 0,
  group_free_count           integer not null default 0,
  gst_rate                   decimal(5,2) not null default 5,
  days_mask                  integer not null default 127,
  color                      text,
  sort_order                 integer not null default 0,
  is_active                  boolean not null default true,
  created_at                 timestamptz not null default now(),
  updated_at                 timestamptz not null default now(),
  check (start_time <> end_time),
  check (days_mask between 1 and 127)
);

alter table public.buffet_session
  add column if not exists diet_mode text not null default 'both',
  add column if not exists weekend_adult_rate decimal(10,2) not null default 0,
  add column if not exists child_rate decimal(10,2) not null default 0,
  add column if not exists weekend_child_rate decimal(10,2) not null default 0,
  add column if not exists non_veg_adult_rate decimal(10,2) not null default 0,
  add column if not exists weekend_non_veg_adult_rate decimal(10,2) not null default 0,
  add column if not exists non_veg_child_rate decimal(10,2) not null default 0,
  add column if not exists weekend_non_veg_child_rate decimal(10,2) not null default 0,
  add column if not exists kids_under_5_free boolean not null default true,
  add column if not exists group_buy_paid integer not null default 0,
  add column if not exists group_free_count integer not null default 0;

create unique index if not exists uq_buffet_session_name
  on public.buffet_session (company_id, lower(name));

create index if not exists idx_buffet_session_list
  on public.buffet_session (company_id, is_active, sort_order);

alter table public.buffet_session enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'buffet_session'
      and policyname = 'buffet_session_company_isolation'
  ) then
    create policy buffet_session_company_isolation on public.buffet_session
      using (company_id = (auth.jwt() ->> 'company_id')::uuid)
      with check (company_id = (auth.jwt() ->> 'company_id')::uuid);
  end if;
end $$;

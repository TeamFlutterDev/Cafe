-- ============================================================
-- Session-Wise Item Closure Migration
-- Allows Cash Counter / authorized staff to close an item for
-- a single meal session (Morning / Afternoon / Dinner) today
-- without permanently deactivating the item.
-- Safe to re-run (idempotent).
-- ============================================================

create table if not exists public.item_session_closure (
  id                uuid primary key default gen_random_uuid(),
  company_id        uuid not null references public.company_master(id) on delete cascade,
  item_id           uuid not null references public.item_master(id) on delete cascade,
  variant_id        uuid references public.item_variant(id) on delete cascade,
  menu_session_id   uuid not null references public.menu_session(id) on delete cascade,
  business_date     text not null,
  is_closed         boolean not null default true,
  reason            text,
  closed_by         uuid references public.user_profiles(id) on delete set null,
  closed_by_name    text,
  closed_at         timestamptz not null default now(),
  reopened_at       timestamptz,
  reopened_by_name  text,
  updated_at        timestamptz not null default now()
);

alter table public.item_session_closure
  add column if not exists variant_id uuid references public.item_variant(id) on delete cascade;

drop index if exists public.uq_item_session_closure_day;

create unique index if not exists uq_isc_group_day
  on public.item_session_closure (company_id, item_id, menu_session_id, business_date)
  where variant_id is null;

create unique index if not exists uq_isc_variant_day
  on public.item_session_closure (company_id, item_id, variant_id, menu_session_id, business_date)
  where variant_id is not null;

create index if not exists idx_isc_company_date
  on public.item_session_closure (company_id, business_date, is_closed);

alter table public.item_session_closure enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'item_session_closure'
      and policyname = 'item_session_closure_company_isolation'
  ) then
    create policy item_session_closure_company_isolation on public.item_session_closure
      using (company_id = (auth.jwt() ->> 'company_id')::uuid)
      with check (company_id = (auth.jwt() ->> 'company_id')::uuid);
  end if;
end $$;

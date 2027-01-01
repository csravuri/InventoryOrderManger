-- IO Manager v2 — Core Schema, RLS Policies, Immutability Triggers, and Atomic RPCs
-- Run in Supabase SQL Editor or via `supabase db push`.
-- Money values are stored as BIGINT integer paise (1 INR = 100 paise).
-- Quantities are stored as BIGINT integer base units.
-- Customer ledger sign convention:
--   +amount_paise => customer owes more (SALE_DUE)
--   -amount_paise => customer paid / credit (PAYMENT)
--   net SUM(amount_paise) > 0 => Outstanding; < 0 => Advance/Credit.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- 1. Organizations, Shops, Memberships
-- ---------------------------------------------------------------------------
create table if not exists public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) > 0),
  owner_user_id uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.shops (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete restrict,
  name text not null check (char_length(trim(name)) > 0),
  code text not null check (char_length(trim(code)) > 0),
  currency_code text not null default 'INR',
  phone text,
  address text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (org_id, code)
);

create table if not exists public.shop_members (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'worker')),
  display_name text,
  email text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (shop_id, user_id)
);

create index if not exists idx_shop_members_user on public.shop_members(user_id) where is_active;
create index if not exists idx_shop_members_shop on public.shop_members(shop_id) where is_active;

-- ---------------------------------------------------------------------------
-- 2. Master Data: UOMs, Items, Conversions, Price Packs, Customers
-- ---------------------------------------------------------------------------
create table if not exists public.uoms (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  code text not null check (char_length(trim(code)) > 0),
  name text not null check (char_length(trim(name)) > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (shop_id, code)
);

create index if not exists idx_uoms_shop_updated on public.uoms(shop_id, updated_at);

create table if not exists public.items (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  sku_code text not null check (char_length(trim(sku_code)) > 0),
  name text not null check (char_length(trim(name)) > 0),
  description text,
  base_uom_id uuid not null references public.uoms(id) on delete restrict,
  image_path text,
  latest_purchase_cost_paise bigint check (latest_purchase_cost_paise is null or latest_purchase_cost_paise >= 0),
  latest_purchase_at timestamptz,
  is_active boolean not null default true,
  version integer not null default 1,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (shop_id, sku_code)
);

create index if not exists idx_items_shop_updated on public.items(shop_id, updated_at);
create index if not exists idx_items_shop_name on public.items(shop_id, lower(name));

create table if not exists public.item_uom_conversions (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  uom_id uuid not null references public.uoms(id) on delete restrict,
  factor_to_base bigint not null check (factor_to_base > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (item_id, uom_id)
);

create index if not exists idx_item_conv_shop_updated on public.item_uom_conversions(shop_id, updated_at);

create table if not exists public.item_price_packs (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  uom_id uuid not null references public.uoms(id) on delete restrict,
  pack_qty bigint not null check (pack_qty > 0),
  base_qty bigint not null check (base_qty > 0),
  price_paise bigint not null check (price_paise >= 0),
  status text not null default 'active' check (status in ('active', 'pending', 'superseded', 'rejected')),
  effective_from timestamptz not null default now(),
  created_by uuid references auth.users(id),
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_price_packs_shop_updated on public.item_price_packs(shop_id, updated_at);
create index if not exists idx_price_packs_item_active on public.item_price_packs(item_id) where status = 'active';

create table if not exists public.customers (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  name text not null check (char_length(trim(name)) > 0),
  phone text,
  address text,
  notes text,
  is_active boolean not null default true,
  version integer not null default 1,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_customers_shop_updated on public.customers(shop_id, updated_at);
create index if not exists idx_customers_shop_name on public.customers(shop_id, lower(name));

-- ---------------------------------------------------------------------------
-- 3. Stock Projection & Immutable Movements
-- ---------------------------------------------------------------------------
create table if not exists public.sku_stock (
  shop_id uuid not null references public.shops(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  qty_base bigint not null default 0,
  version bigint not null default 0,
  updated_at timestamptz not null default now(),
  primary key (shop_id, item_id)
);

create index if not exists idx_sku_stock_shop_updated on public.sku_stock(shop_id, updated_at);

create table if not exists public.stock_movements (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  qty_delta_base bigint not null,
  movement_type text not null check (
    movement_type in (
      'PURCHASE_IN',
      'SALE_OUT',
      'STOCK_ADJUSTMENT_IN',
      'STOCK_ADJUSTMENT_OUT',
      'REVERSAL_IN',
      'REVERSAL_OUT'
    )
  ),
  ref_type text not null,
  ref_id uuid not null,
  note text,
  device_id text,
  created_by uuid references auth.users(id),
  event_time timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_stock_movements_shop_time on public.stock_movements(shop_id, server_received_at);
create index if not exists idx_stock_movements_item on public.stock_movements(shop_id, item_id, event_time desc);

-- ---------------------------------------------------------------------------
-- 4. Purchases, Sales, Payments, Customer Ledger, Stock Audits
-- ---------------------------------------------------------------------------
create table if not exists public.purchases (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  purchase_no text not null,
  supplier_name text,
  supplier_ref text,
  notes text,
  total_cost_paise bigint not null default 0 check (total_cost_paise >= 0),
  status text not null default 'posted' check (status in ('posted', 'reversed')),
  device_id text,
  created_by uuid references auth.users(id),
  purchase_time timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_purchases_shop_time on public.purchases(shop_id, server_received_at);

create table if not exists public.purchase_lines (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  purchase_id uuid not null references public.purchases(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  item_name_snapshot text not null,
  uom_id uuid not null references public.uoms(id) on delete restrict,
  uom_code_snapshot text not null,
  entered_qty bigint not null check (entered_qty > 0),
  conversion_factor_snapshot bigint not null check (conversion_factor_snapshot > 0),
  base_qty bigint not null check (base_qty > 0),
  unit_cost_paise bigint not null check (unit_cost_paise >= 0),
  line_cost_paise bigint not null check (line_cost_paise >= 0),
  created_at timestamptz not null default now()
);

create index if not exists idx_purchase_lines_purchase on public.purchase_lines(purchase_id);

create table if not exists public.sales (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  order_no text not null,
  customer_id uuid references public.customers(id) on delete restrict,
  customer_name_snapshot text,
  subtotal_paise bigint not null check (subtotal_paise >= 0),
  discount_paise bigint not null default 0 check (discount_paise >= 0),
  final_total_paise bigint not null check (final_total_paise >= 0),
  collected_paise bigint not null default 0 check (collected_paise >= 0),
  notes text,
  status text not null default 'completed' check (status in ('completed', 'reversed')),
  device_id text,
  created_by uuid references auth.users(id),
  sale_time timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_sales_shop_received on public.sales(shop_id, server_received_at);
create index if not exists idx_sales_shop_sale_time on public.sales(shop_id, sale_time desc);

create table if not exists public.sale_lines (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  sale_id uuid not null references public.sales(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  item_name_snapshot text not null,
  sku_code_snapshot text not null,
  uom_id uuid not null references public.uoms(id) on delete restrict,
  uom_code_snapshot text not null,
  entered_qty bigint not null check (entered_qty > 0),
  conversion_factor_snapshot bigint not null check (conversion_factor_snapshot > 0),
  base_qty bigint not null check (base_qty > 0),
  calculated_paise bigint not null check (calculated_paise >= 0),
  line_discount_paise bigint not null default 0 check (line_discount_paise >= 0),
  final_line_paise bigint not null check (final_line_paise >= 0),
  is_manual_price boolean not null default false,
  pricing_breakdown_json jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_sale_lines_sale on public.sale_lines(sale_id);

create table if not exists public.payments (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  customer_id uuid not null references public.customers(id) on delete restrict,
  amount_paise bigint not null check (amount_paise > 0),
  method text,
  notes text,
  status text not null default 'posted' check (status in ('posted', 'reversed')),
  device_id text,
  created_by uuid references auth.users(id),
  payment_time timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_payments_shop_received on public.payments(shop_id, server_received_at);

create table if not exists public.customer_ledger (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  customer_id uuid not null references public.customers(id) on delete restrict,
  entry_type text not null check (entry_type in ('SALE_DUE', 'PAYMENT', 'REVERSAL')),
  amount_paise bigint not null,
  ref_type text not null,
  ref_id uuid not null,
  notes text,
  device_id text,
  created_by uuid references auth.users(id),
  event_time timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_customer_ledger_shop_received on public.customer_ledger(shop_id, server_received_at);
create index if not exists idx_customer_ledger_customer on public.customer_ledger(shop_id, customer_id, event_time desc);

create table if not exists public.stock_audits (
  id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  item_id uuid not null references public.items(id) on delete restrict,
  system_qty_base bigint not null,
  counted_qty_base bigint not null,
  diff_qty_base bigint not null,
  reason text,
  device_id text,
  created_by uuid references auth.users(id),
  audit_time timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_stock_audits_shop_received on public.stock_audits(shop_id, server_received_at);

-- ---------------------------------------------------------------------------
-- 5. Sync Idempotency Log
-- ---------------------------------------------------------------------------
create table if not exists public.sync_events (
  event_id uuid primary key,
  shop_id uuid not null references public.shops(id) on delete restrict,
  device_id text not null,
  event_type text not null,
  actor_user_id uuid references auth.users(id),
  payload jsonb not null,
  result jsonb not null default '{}'::jsonb,
  received_at timestamptz not null default now()
);

create index if not exists idx_sync_events_shop_received on public.sync_events(shop_id, received_at desc);

-- ---------------------------------------------------------------------------
-- 6. Immutability Guard Triggers (no physical deletes on posted history)
-- ---------------------------------------------------------------------------
create or replace function public.prevent_delete_posted()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Posted records in % cannot be deleted. Use a compensating reversal entry.', tg_table_name;
end;
$$;

do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'stock_movements',
    'customer_ledger',
    'sales',
    'sale_lines',
    'purchases',
    'purchase_lines',
    'payments',
    'stock_audits',
    'sync_events'
  ] loop
    execute format('drop trigger if exists trg_no_delete_%I on public.%I;', tbl, tbl);
    execute format(
      'create trigger trg_no_delete_%I before delete on public.%I for each row execute function public.prevent_delete_posted();',
      tbl, tbl
    );
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Security Helper Functions (avoid recursive RLS)
-- ---------------------------------------------------------------------------
create or replace function public.is_shop_member(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.shop_members sm
    where sm.shop_id = p_shop_id
      and sm.user_id = auth.uid()
      and sm.is_active = true
  );
$$;

create or replace function public.is_shop_owner(p_shop_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.shop_members sm
    where sm.shop_id = p_shop_id
      and sm.user_id = auth.uid()
      and sm.role = 'owner'
      and sm.is_active = true
  );
$$;

create or replace function public.is_org_owner(p_org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.organizations o
    where o.id = p_org_id
      and o.owner_user_id = auth.uid()
  );
$$;

-- ---------------------------------------------------------------------------
-- 8. Row Level Security (strict shop isolation)
-- ---------------------------------------------------------------------------
alter table public.organizations enable row level security;
alter table public.shops enable row level security;
alter table public.shop_members enable row level security;
alter table public.uoms enable row level security;
alter table public.items enable row level security;
alter table public.item_uom_conversions enable row level security;
alter table public.item_price_packs enable row level security;
alter table public.customers enable row level security;
alter table public.sku_stock enable row level security;
alter table public.stock_movements enable row level security;
alter table public.purchases enable row level security;
alter table public.purchase_lines enable row level security;
alter table public.sales enable row level security;
alter table public.sale_lines enable row level security;
alter table public.payments enable row level security;
alter table public.customer_ledger enable row level security;
alter table public.stock_audits enable row level security;
alter table public.sync_events enable row level security;

drop policy if exists org_select_member on public.organizations;
create policy org_select_member on public.organizations
  for select using (
    owner_user_id = auth.uid()
    or exists (
      select 1 from public.shops s
      join public.shop_members sm on sm.shop_id = s.id
      where s.org_id = organizations.id
        and sm.user_id = auth.uid()
        and sm.is_active = true
    )
  );

drop policy if exists org_insert_owner on public.organizations;
create policy org_insert_owner on public.organizations
  for insert with check (owner_user_id = auth.uid());

drop policy if exists shops_select_member on public.shops;
create policy shops_select_member on public.shops
  for select using (public.is_shop_member(id) or public.is_org_owner(org_id));

drop policy if exists shops_insert_owner on public.shops;
create policy shops_insert_owner on public.shops
  for insert with check (public.is_org_owner(org_id));

drop policy if exists shops_update_owner on public.shops;
create policy shops_update_owner on public.shops
  for update using (public.is_shop_owner(id) or public.is_org_owner(org_id));

drop policy if exists shop_members_select on public.shop_members;
create policy shop_members_select on public.shop_members
  for select using (user_id = auth.uid() or public.is_shop_owner(shop_id));

drop policy if exists shop_members_manage_owner on public.shop_members;
create policy shop_members_manage_owner on public.shop_members
  for all using (public.is_shop_owner(shop_id))
  with check (public.is_shop_owner(shop_id));

-- Shop-scoped read/write policies for master tables
do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'uoms',
    'items',
    'item_uom_conversions',
    'item_price_packs',
    'customers'
  ] loop
    execute format('drop policy if exists %I_member_select on public.%I;', tbl, tbl);
    execute format(
      'create policy %I_member_select on public.%I for select using (public.is_shop_member(shop_id));',
      tbl, tbl
    );
    execute format('drop policy if exists %I_member_insert on public.%I;', tbl, tbl);
    execute format(
      'create policy %I_member_insert on public.%I for insert with check (public.is_shop_member(shop_id));',
      tbl, tbl
    );
    execute format('drop policy if exists %I_member_update on public.%I;', tbl, tbl);
    execute format(
      'create policy %I_member_update on public.%I for update using (public.is_shop_member(shop_id)) with check (public.is_shop_member(shop_id));',
      tbl, tbl
    );
  end loop;
end;
$$;

-- Shop-scoped read-only policies for posted/ledger tables (writes go through API/RPC)
do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'sku_stock',
    'stock_movements',
    'purchases',
    'purchase_lines',
    'sales',
    'sale_lines',
    'payments',
    'customer_ledger',
    'stock_audits',
    'sync_events'
  ] loop
    execute format('drop policy if exists %I_member_select on public.%I;', tbl, tbl);
    execute format(
      'create policy %I_member_select on public.%I for select using (public.is_shop_member(shop_id));',
      tbl, tbl
    );
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Atomic Helper RPCs (called by Node.js API service role)
-- ---------------------------------------------------------------------------
create or replace function public.increment_sku_stock(
  p_shop_id uuid,
  p_item_id uuid,
  p_qty_delta bigint
)
returns public.sku_stock
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.sku_stock;
begin
  insert into public.sku_stock (shop_id, item_id, qty_base, version, updated_at)
  values (p_shop_id, p_item_id, p_qty_delta, 1, now())
  on conflict (shop_id, item_id) do update
    set qty_base = public.sku_stock.qty_base + excluded.qty_base,
        version = public.sku_stock.version + 1,
        updated_at = now()
  returning * into v_row;

  return v_row;
end;
$$;

create or replace function public.seed_default_uoms(p_shop_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.uoms (id, shop_id, code, name, is_active)
  values
    (gen_random_uuid(), p_shop_id, 'PCS', 'Piece', true),
    (gen_random_uuid(), p_shop_id, 'DOZ', 'Dozen', true),
    (gen_random_uuid(), p_shop_id, 'PKT', 'Packet', true),
    (gen_random_uuid(), p_shop_id, 'BOX', 'Box', true),
    (gen_random_uuid(), p_shop_id, 'SET', 'Set', true),
    (gen_random_uuid(), p_shop_id, 'KG', 'Kilogram', true),
    (gen_random_uuid(), p_shop_id, 'GM', 'Gram', true),
    (gen_random_uuid(), p_shop_id, 'MTR', 'Meter', true),
    (gen_random_uuid(), p_shop_id, 'ROLL', 'Roll', true)
  on conflict (shop_id, code) do nothing;
end;
$$;

-- Recomputes sku_stock deterministically from immutable stock_movements.
create or replace function public.reconcile_sku_stock(
  p_shop_id uuid,
  p_item_id uuid
)
returns public.sku_stock
language plpgsql
security definer
set search_path = public
as $$
declare
  v_total bigint;
  v_row public.sku_stock;
begin
  select coalesce(sum(qty_delta_base), 0)::bigint
    into v_total
    from public.stock_movements
   where shop_id = p_shop_id
     and item_id = p_item_id;

  insert into public.sku_stock (shop_id, item_id, qty_base, version, updated_at)
  values (p_shop_id, p_item_id, v_total, 1, now())
  on conflict (shop_id, item_id) do update
    set qty_base = excluded.qty_base,
        version = public.sku_stock.version + 1,
        updated_at = now()
  returning * into v_row;

  return v_row;
end;
$$;

-- Restrict direct execution of privileged RPCs to service_role only.
revoke execute on function public.increment_sku_stock(uuid, uuid, bigint) from public, anon, authenticated;
revoke execute on function public.reconcile_sku_stock(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.seed_default_uoms(uuid) from public, anon, authenticated;
grant execute on function public.increment_sku_stock(uuid, uuid, bigint) to service_role;
grant execute on function public.reconcile_sku_stock(uuid, uuid) to service_role;
grant execute on function public.seed_default_uoms(uuid) to service_role;

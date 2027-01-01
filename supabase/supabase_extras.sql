-- Run this ONCE in Supabase Dashboard -> SQL Editor AFTER `prisma db push`.
-- Safe & idempotent: contains NO CREATE TABLE statements (Prisma manages tables).
-- Adds:
--   1. Helper functions (is_shop_member, is_shop_owner, is_org_owner)
--   2. Row Level Security (locks down direct PostgREST access with publishable key)
--   3. No-delete triggers on posted transaction/history tables
--   4. `item-images` Storage bucket + shop-scoped upload policies

-- ---------------------------------------------------------------------------
-- 1. Helper Functions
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
-- 2. Immutability Guard Triggers (prevent deleting posted history)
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
-- 3. Row Level Security (protects direct Supabase API; Node/Prisma API still works)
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

drop policy if exists shops_select_member on public.shops;
create policy shops_select_member on public.shops
  for select using (public.is_shop_member(id) or public.is_org_owner(org_id));

drop policy if exists shop_members_select on public.shop_members;
create policy shop_members_select on public.shop_members
  for select using (user_id = auth.uid() or public.is_shop_owner(shop_id));

do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'uoms',
    'items',
    'item_uom_conversions',
    'item_price_packs',
    'customers',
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
-- 4. Storage Bucket for Item Photos (`item-images`)
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('item-images', 'item-images', true)
on conflict (id) do nothing;

drop policy if exists "item_images_public_read" on storage.objects;
create policy "item_images_public_read" on storage.objects
  for select using (bucket_id = 'item-images');

drop policy if exists "item_images_member_upload" on storage.objects;
create policy "item_images_member_upload" on storage.objects
  for insert with check (
    bucket_id = 'item-images'
    and auth.role() = 'authenticated'
    and name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
    and public.is_shop_member((storage.foldername(name))[1]::uuid)
  );

drop policy if exists "item_images_member_update" on storage.objects;
create policy "item_images_member_update" on storage.objects
  for update using (
    bucket_id = 'item-images'
    and auth.role() = 'authenticated'
    and name ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/'
    and public.is_shop_member((storage.foldername(name))[1]::uuid)
  );

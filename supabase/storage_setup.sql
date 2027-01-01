-- Optional Storage setup for item photos (Supabase Storage free tier).
-- Bucket path convention: {shop_id}/{item_id}.jpg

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

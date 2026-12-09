-- راه‌اندازی دیتابیس سایت املاک رسالت برای پروژه wbujwfjryikfvojlcuvz
-- این اسکریپت داده‌های قبلی جدول را حذف نمی‌کند.
create extension if not exists pgcrypto;

create table if not exists public.properties (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  type text not null,
  property_type text,
  city text not null,
  area text,
  area_size numeric,
  rooms text,
  price numeric,
  deposit numeric,
  rent numeric,
  phone text not null,
  description text,
  image_urls jsonb not null default '[]'::jsonb,
  approval_status text not null default 'pending' check (approval_status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

alter table public.properties add column if not exists property_type text;
alter table public.properties add column if not exists area_size numeric;
alter table public.properties add column if not exists rooms text;
alter table public.properties add column if not exists deposit numeric;
alter table public.properties add column if not exists rent numeric;
alter table public.properties add column if not exists image_urls jsonb not null default '[]'::jsonb;
alter table public.properties add column if not exists approval_status text not null default 'pending';
alter table public.properties add column if not exists created_at timestamptz not null default now();
alter table public.properties add column if not exists owner_id uuid references auth.users(id) on delete set null;
alter table public.properties add column if not exists reposted_at timestamptz;
alter table public.properties add column if not exists display_order_at timestamptz generated always as (coalesce(reposted_at,created_at)) stored;


create table if not exists public.rental_requests (
  id uuid primary key default gen_random_uuid(),
  requester_name text not null,
  phone text not null,
  property_type text not null,
  city text not null,
  area text,
  area_size numeric,
  rooms text,
  max_deposit numeric,
  max_rent numeric,
  details text,
  status text not null default 'new' check (status in ('new','contacted','visit','completed','closed')),
  created_at timestamptz not null default now()
);
alter table public.rental_requests add column if not exists province text;
alter table public.rental_requests add column if not exists public_consent boolean not null default false;
alter table public.rental_requests add column if not exists approval_status text not null default 'pending';
create index if not exists rental_requests_created_at_idx on public.rental_requests(created_at desc);
create index if not exists rental_requests_public_approved_idx on public.rental_requests(approval_status, created_at desc) where public_consent = true;

create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.properties enable row level security;
alter table public.admin_users enable row level security;

grant select on public.properties to anon, authenticated;
grant update, delete on public.properties to authenticated;
grant select on public.admin_users to authenticated;

drop policy if exists "public can read approved properties" on public.properties;
create policy "public can read approved properties" on public.properties
for select to anon, authenticated using (approval_status = 'approved' or exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

drop policy if exists "public can submit pending properties" on public.properties;
revoke insert on public.properties from anon, authenticated;

drop policy if exists "admins can update properties" on public.properties;
create policy "admins can update properties" on public.properties
for update to authenticated using (exists (select 1 from public.admin_users au where au.user_id = auth.uid()))
with check (exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

drop policy if exists "admins can delete properties" on public.properties;
create policy "admins can delete properties" on public.properties
for delete to authenticated using (exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

drop policy if exists "admins can read own admin row" on public.admin_users;
create policy "admins can read own admin row" on public.admin_users
for select to authenticated using (user_id = auth.uid());


-- درخواست‌های اجاره خصوصی هستند: بازدیدکنندگان فقط اجازه ثبت دارند؛ فقط مدیر مجاز به خواندن و تغییر وضعیت است.
alter table public.rental_requests enable row level security;
grant insert on public.rental_requests to anon, authenticated;
grant select, update on public.rental_requests to anon, authenticated;

drop policy if exists "public can submit rental requests" on public.rental_requests;
create policy "public can submit rental requests" on public.rental_requests
for insert to anon, authenticated with check (public_consent = true);

drop policy if exists "public can read approved consented rental requests" on public.rental_requests;
create policy "public can read approved consented rental requests" on public.rental_requests
for select to anon, authenticated using (approval_status = 'approved' and public_consent = true);

drop policy if exists "admins can read rental requests" on public.rental_requests;
create policy "admins can read rental requests" on public.rental_requests
for select to authenticated using (exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

drop policy if exists "admins can update rental requests" on public.rental_requests;
create policy "admins can update rental requests" on public.rental_requests
for update to authenticated using (exists (select 1 from public.admin_users au where au.user_id = auth.uid()))
with check (exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

-- Storage: bucket عمومی برای نمایش عکس‌ها؛ آپلود برای بازدیدکننده مجاز است.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('property-photos','property-photos',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "public can upload property photos" on storage.objects;
create policy "public can upload property photos" on storage.objects
for insert to anon, authenticated with check (bucket_id = 'property-photos');

drop policy if exists "public can view property photos" on storage.objects;
create policy "public can view property photos" on storage.objects
for select to anon, authenticated using (bucket_id = 'property-photos');

drop policy if exists "admins can delete property photos" on storage.objects;
create policy "admins can delete property photos" on storage.objects
for delete to authenticated using (bucket_id = 'property-photos' and exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

-- گام نهایی ساخت مدیر:
-- 1) در Supabase > Authentication > Users یک کاربر مدیر بسازید (یا از فرم ثبت‌نام Auth بسازید).
-- 2) UUID همان کاربر را کپی کنید و به جای UUID_HERE در دستور زیر بگذارید و اجرا کنید:
-- insert into public.admin_users(user_id) values ('UUID_HERE');

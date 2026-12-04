-- ایجاد جدول خصوصی درخواست اجاره برای رَسا ملک
-- اجرای این فایل، آگهی‌ها و اطلاعات قبلی را حذف یا تغییر نمی‌دهد.

create extension if not exists pgcrypto;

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
  status text not null default 'new'
    check (status in ('new','contacted','visit','completed','closed')),
  created_at timestamptz not null default now()
);

create index if not exists rental_requests_created_at_idx
on public.rental_requests(created_at desc);

alter table public.rental_requests enable row level security;

grant insert on public.rental_requests to anon, authenticated;
grant select, update on public.rental_requests to authenticated;

drop policy if exists "public can submit rental requests" on public.rental_requests;
create policy "public can submit rental requests"
on public.rental_requests
for insert to anon, authenticated
with check (true);

drop policy if exists "admins can read rental requests" on public.rental_requests;
create policy "admins can read rental requests"
on public.rental_requests
for select to authenticated
using (
  exists (
    select 1 from public.admin_users au
    where au.user_id = auth.uid()
  )
);

drop policy if exists "admins can update rental requests" on public.rental_requests;
create policy "admins can update rental requests"
on public.rental_requests
for update to authenticated
using (
  exists (
    select 1 from public.admin_users au
    where au.user_id = auth.uid()
  )
)
with check (
  exists (
    select 1 from public.admin_users au
    where au.user_id = auth.uid()
  )
);

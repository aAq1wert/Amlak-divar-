-- راه‌اندازی پرداخت کارت‌به‌کارت رَسا ملک
-- نسخه هماهنگ با آگهی‌های متصل به حساب کاربر

alter table public.properties add column if not exists owner_id uuid references auth.users(id) on delete set null;
alter table public.properties add column if not exists reposted_at timestamptz;
alter table public.properties add column if not exists display_order_at timestamptz generated always as (coalesce(reposted_at,created_at)) stored;

-- 1) تابع ثبت آگهی متصل به حساب کاربر
create or replace function public.create_property_pending(
  p_title text,p_type text,p_property_type text,p_city text,p_area text,
  p_area_size numeric,p_rooms text,p_price numeric,p_deposit numeric,
  p_rent numeric,p_phone text,p_description text,p_image_urls text
)
returns text language plpgsql security definer set search_path = public
as $$
declare v_id text;
begin
  if auth.uid() is null then raise exception 'برای ثبت آگهی ابتدا وارد حساب کاربری شوید'; end if;
  if nullif(trim(coalesce(p_title,'')), '') is null
     or nullif(trim(coalesce(p_city,'')), '') is null
     or nullif(trim(coalesce(p_phone,'')), '') is null then
    raise exception 'عنوان، شهر و شماره تماس الزامی است';
  end if;
  insert into public.properties (
    title,type,property_type,city,area,area_size,rooms,price,deposit,rent,
    phone,description,image_urls,approval_status,owner_id,reposted_at
  ) values (
    p_title,p_type,p_property_type,p_city,p_area,p_area_size,p_rooms,p_price,
    p_deposit,p_rent,p_phone,p_description,coalesce(p_image_urls,'[]'),
    case when p_type='خرید' then 'approved' else 'pending' end,auth.uid(),null
  ) returning id::text into v_id;
  return v_id::text;
end;
$$;
revoke all on function public.create_property_pending(text,text,text,text,text,numeric,text,numeric,numeric,numeric,text,text,text) from public,anon;
grant execute on function public.create_property_pending(text,text,text,text,text,numeric,text,numeric,numeric,numeric,text,text,text) to authenticated;

-- 2) تابع تشخیص آگهی در انتظار پرداخت
create or replace function public.is_pending_property(p_property_id bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.properties
    where id = p_property_id
      and approval_status = 'pending'
  );
$$;

revoke all on function public.is_pending_property(bigint) from public;
grant execute on function public.is_pending_property(bigint) to anon, authenticated;


-- 3) جدول رسیدهای پرداخت
create table if not exists public.payment_submissions (
  id uuid primary key default gen_random_uuid(),
  property_id bigint not null references public.properties(id) on delete cascade,
  amount integer not null check (amount = 30000),
  receipt_path text not null,
  reference text,
  status text not null default 'pending'
    check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create index if not exists payment_submissions_status_created_idx
  on public.payment_submissions(status, created_at desc);

create unique index if not exists one_pending_payment_per_property
  on public.payment_submissions(property_id)
  where status = 'pending';

alter table public.payment_submissions enable row level security;

grant insert on public.payment_submissions to anon, authenticated;
grant select on public.payment_submissions to authenticated;

drop policy if exists "public can submit payment receipts" on public.payment_submissions;
create policy "public can submit payment receipts"
on public.payment_submissions
for insert to anon, authenticated
with check (
  amount = 30000
  and status = 'pending'
  and public.is_pending_property(property_id)
);

drop policy if exists "admins can read payment submissions" on public.payment_submissions;
create policy "admins can read payment submissions"
on public.payment_submissions
for select to authenticated
using (
  exists (
    select 1 from public.admin_users au
    where au.user_id = auth.uid()
  )
);


-- 4) فضای خصوصی ذخیره رسیدها (حداکثر ۵ مگابایت)
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'payment-receipts',
  'payment-receipts',
  false,
  5242880,
  array['image/jpeg','image/png','image/webp','application/pdf']
)
on conflict (id) do update
set public = false,
    file_size_limit = 5242880,
    allowed_mime_types = array['image/jpeg','image/png','image/webp','application/pdf'];

drop policy if exists "public can upload payment receipts" on storage.objects;
create policy "public can upload payment receipts"
on storage.objects
for insert to anon, authenticated
with check (
  bucket_id = 'payment-receipts'
  and case
    when split_part(name, '/', 1) ~ '^[0-9]+$'
    then public.is_pending_property(split_part(name, '/', 1)::bigint)
    else false
  end
);

drop policy if exists "admins can read payment receipts" on storage.objects;
create policy "admins can read payment receipts"
on storage.objects
for select to authenticated
using (
  bucket_id = 'payment-receipts'
  and exists (
    select 1 from public.admin_users au
    where au.user_id = auth.uid()
  )
);


-- 5) تأیید یا رد رسید توسط مدیر مجاز
create or replace function public.admin_review_property_payment(
  p_payment_id uuid,
  p_approve boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_property_id bigint;
begin
  if auth.uid() is null or not exists (
    select 1 from public.admin_users au
    where au.user_id = auth.uid()
  ) then
    raise exception 'اجازه انجام این عملیات را ندارید';
  end if;

  select property_id
    into v_property_id
  from public.payment_submissions
  where id = p_payment_id
    and status = 'pending'
  for update;

  if v_property_id is null then
    raise exception 'پرداخت پیدا نشد یا قبلاً بررسی شده است';
  end if;

  if p_approve then
    update public.payment_submissions
      set status = 'approved'
    where id = p_payment_id;

    update public.properties
      set approval_status = 'approved'
    where id = v_property_id
      and approval_status = 'pending';
  else
    update public.payment_submissions
      set status = 'rejected'
    where id = p_payment_id;
  end if;
end;
$$;

revoke all on function public.admin_review_property_payment(uuid,boolean) from public;
grant execute on function public.admin_review_property_payment(uuid,boolean) to authenticated;

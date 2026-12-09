-- پشتیبانی سراسری رَسا ملک: افزودن استان بدون حذف یا تغییر آگهی‌های قبلی
-- این فایل را فقط یک‌بار در Supabase > SQL Editor اجرا کنید.
-- ستون province برای رکوردهای قبلی NULL می‌ماند؛ داده‌های قبلی دست‌نخورده هستند.

begin;

alter table public.properties
  add column if not exists province text;

alter table public.rental_requests
  add column if not exists province text;

create index if not exists properties_province_city_status_idx
  on public.properties (province, city, approval_status);

-- نسخه جدید RPC برای ثبت آگهی؛ تابع قبلی حذف نمی‌شود تا سازگاری حفظ شود.
create or replace function public.create_property_pending_v2(
  p_title text,
  p_type text,
  p_property_type text,
  p_province text,
  p_city text,
  p_area text,
  p_area_size numeric,
  p_rooms text,
  p_price numeric,
  p_deposit numeric,
  p_rent numeric,
  p_phone text,
  p_description text,
  p_image_urls text
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id text;
begin
  if auth.uid() is null then
    raise exception 'برای ثبت آگهی ابتدا وارد حساب کاربری شوید';
  end if;

  if nullif(trim(coalesce(p_title, '')), '') is null
     or nullif(trim(coalesce(p_province, '')), '') is null
     or nullif(trim(coalesce(p_city, '')), '') is null
     or nullif(trim(coalesce(p_phone, '')), '') is null then
    raise exception 'عنوان، استان، شهر و شماره تماس الزامی است';
  end if;

  insert into public.properties (
    title, type, property_type, province, city, area, area_size, rooms,
    price, deposit, rent, phone, description, image_urls,
    approval_status, owner_id, reposted_at
  )
  values (
    p_title, p_type, p_property_type, trim(p_province), trim(p_city),
    p_area, p_area_size, p_rooms, p_price, p_deposit, p_rent,
    p_phone, p_description, coalesce(p_image_urls, '[]')::jsonb,
    case when p_type = 'خرید' then 'approved' else 'pending' end,
    auth.uid(), null
  )
  returning id::text into v_id;

  return v_id;
end;
$$;

revoke all on function public.create_property_pending_v2(
  text,text,text,text,text,text,numeric,text,numeric,numeric,numeric,text,text,text
) from public, anon;

grant execute on function public.create_property_pending_v2(
  text,text,text,text,text,text,numeric,text,numeric,numeric,numeric,text,text,text
) to authenticated;

commit;

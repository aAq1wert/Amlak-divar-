-- اتصال امن آگهی‌ها به حساب کاربری و بازنشر هفتگی آگهی‌های رهن و اجاره
-- این فایل را یک‌بار در Supabase > SQL Editor اجرا کنید.
-- شناسه حساب از auth.uid() گرفته می‌شود؛ مرورگر اجازه تعیین مالک دلخواه ندارد.

alter table public.properties
  add column if not exists owner_id uuid references auth.users(id) on delete set null,
  add column if not exists reposted_at timestamptz;

create index if not exists properties_owner_rental_idx
  on public.properties(owner_id, approval_status, type);
alter table public.properties add column if not exists display_order_at timestamptz generated always as (coalesce(reposted_at, created_at)) stored;
create index if not exists properties_repost_order_idx
  on public.properties(display_order_at desc);

revoke insert on public.properties from anon, authenticated;
grant select on public.properties to anon, authenticated;
grant update, delete on public.properties to authenticated;
drop policy if exists "public can submit pending properties" on public.properties;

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

create or replace function public.get_my_rental_repost_status()
returns table(property_id text,reposted_at timestamptz,can_repost_at timestamptz)
language sql stable security definer set search_path = public
as $$
  select p.id::text,p.reposted_at,
         case when p.reposted_at is null then now() else p.reposted_at+interval '7 days' end
  from public.properties p
  where auth.uid() is not null and p.owner_id=auth.uid()
    and p.approval_status='approved' and p.type in ('رهن','اجاره','رهن و اجاره');
$$;
revoke all on function public.get_my_rental_repost_status() from public,anon;
grant execute on function public.get_my_rental_repost_status() to authenticated;

create or replace function public.repost_property(p_property_id text)
returns timestamptz language plpgsql security definer set search_path = public
as $$
declare v_owner uuid;v_status text;v_type text;v_last_repost timestamptz;v_new_repost timestamptz;
begin
  if auth.uid() is null then raise exception 'برای بازنشر ابتدا وارد حساب کاربری شوید'; end if;
  select p.owner_id,p.approval_status,p.type,p.reposted_at
    into v_owner,v_status,v_type,v_last_repost
  from public.properties p where p.id::text=p_property_id for update;
  if not found then raise exception 'آگهی پیدا نشد'; end if;
  if v_owner is distinct from auth.uid() then raise exception 'فقط صاحب این آگهی اجازه بازنشر دارد'; end if;
  if v_status<>'approved' or v_type not in ('رهن','اجاره','رهن و اجاره') then
    raise exception 'فقط آگهی منتشرشده رهن و اجاره قابل بازنشر است';
  end if;
  if v_last_repost is not null and v_last_repost>now()-interval '7 days' then
    raise exception 'برای بازنشر دوباره باید ۷ روز کامل از بازنشر قبلی بگذرد';
  end if;
  update public.properties set reposted_at=now()
   where id::text=p_property_id returning reposted_at into v_new_repost;
  return v_new_repost;
end;
$$;
revoke all on function public.repost_property(text) from public,anon;
grant execute on function public.repost_property(text) to authenticated;

-- حذف فقط آگهی منتشرشده توسط مدیر؛ شناسه به‌صورت متن برای سازگاری bigint/uuid
drop function if exists public.admin_delete_property(bigint);
drop function if exists public.admin_delete_property(text);
create or replace function public.admin_delete_property(p_property_id text)
returns boolean language plpgsql security definer set search_path = public
as $$
declare v_status text;
begin
  if auth.uid() is null or not exists(select 1 from public.admin_users where user_id=auth.uid()) then
    raise exception 'اجازه حذف آگهی را ندارید';
  end if;
  select approval_status into v_status
  from public.properties where id::text=p_property_id for update;
  if not found then raise exception 'آگهی موردنظر پیدا نشد'; end if;
  if v_status<>'approved' then raise exception 'از این بخش فقط آگهی منتشرشده قابل حذف است'; end if;
  delete from public.payment_submissions where property_id::text=p_property_id;
  delete from public.properties where id::text=p_property_id and approval_status='approved';
  return true;
end;
$$;
revoke all on function public.admin_delete_property(text) from public,anon;
grant execute on function public.admin_delete_property(text) to authenticated;

-- آگهی‌های قدیمی owner_id ندارند؛ برای جلوگیری از تصاحب حساب، خودکار به کسی واگذار نمی‌شوند.

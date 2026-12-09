-- مهاجرت بازنشر رایگان همه آگهی‌های کاربر با فاصله ۲۴ ساعت
-- این فایل را یک‌بار در Supabase > SQL Editor اجرا کنید.
-- اطلاعات آگهی‌ها و کاربران حذف یا بازنویسی نمی‌شود.
begin;

alter table public.properties
  add column if not exists repost_count integer not null default 0;

alter table public.properties
  drop constraint if exists properties_repost_count_nonnegative;
alter table public.properties
  add constraint properties_repost_count_nonnegative check (repost_count >= 0);

drop function if exists public.get_my_rental_repost_status();
create function public.get_my_rental_repost_status()
returns table(property_id text,reposted_at timestamptz,can_repost_at timestamptz,repost_count integer)
language sql stable security definer set search_path = public
as $$
  select p.id::text,p.reposted_at,
         case when p.reposted_at is null then now() else p.reposted_at + interval '24 hours' end,
         p.repost_count
  from public.properties p
  where auth.uid() is not null and p.owner_id=auth.uid()
    and p.approval_status='approved';
$$;
revoke all on function public.get_my_rental_repost_status() from public,anon;
grant execute on function public.get_my_rental_repost_status() to authenticated;

drop function if exists public.get_my_properties();
create function public.get_my_properties()
returns table(
  property_id text,title text,property_type text,city text,
  approval_status text,created_at timestamptz,reposted_at timestamptz,
  can_repost_at timestamptz,repost_count integer,type text
)
language sql stable security definer set search_path = public
as $$
  select p.id::text,p.title,p.property_type,p.city,p.approval_status,
         p.created_at,p.reposted_at,
         case when p.reposted_at is null then now() else p.reposted_at + interval '24 hours' end,
         p.repost_count,p.type
  from public.properties p
  where auth.uid() is not null and p.owner_id=auth.uid()
  order by coalesce(p.reposted_at,p.created_at) desc;
$$;
revoke all on function public.get_my_properties() from public,anon;
grant execute on function public.get_my_properties() to authenticated;

create or replace function public.repost_property(p_property_id text)
returns timestamptz language plpgsql security definer set search_path = public
as $$
declare v_owner uuid;v_status text;v_last_repost timestamptz;v_new_repost timestamptz;
begin
  if auth.uid() is null then raise exception 'برای بازنشر ابتدا وارد حساب کاربری شوید'; end if;
  select p.owner_id,p.approval_status,p.reposted_at
    into v_owner,v_status,v_last_repost
  from public.properties p where p.id::text=p_property_id for update;
  if not found then raise exception 'آگهی پیدا نشد'; end if;
  if v_owner is distinct from auth.uid() then raise exception 'فقط صاحب این آگهی اجازه بازنشر دارد'; end if;
  if v_status<>'approved' then raise exception 'فقط آگهی تأیید و منتشرشده قابل بازنشر است'; end if;
  if v_last_repost is not null and v_last_repost>now()-interval '24 hours' then
    raise exception 'برای بازنشر دوباره باید ۲۴ ساعت کامل بگذرد';
  end if;
  update public.properties
     set reposted_at=now(),repost_count=coalesce(repost_count,0)+1
   where id::text=p_property_id returning reposted_at into v_new_repost;
  return v_new_repost;
end;
$$;
revoke all on function public.repost_property(text) from public,anon;
grant execute on function public.repost_property(text) to authenticated;

commit;


-- وضعیت فعال/غیرفعال تقاضای خرید؛ کنترل فقط برای مالک همان آگهی
begin;
alter table public.properties
  add column if not exists is_active boolean not null default true;

-- بازدیدکنندگان فقط تقاضاهای فعال را می‌بینند؛ مدیر همچنان برای بررسی به همه آگهی‌های تأییدشده دسترسی دارد.
drop policy if exists "public can read approved properties" on public.properties;
create policy "public can read approved properties" on public.properties
for select to anon, authenticated
using (
  (approval_status = 'approved' and (type <> 'خرید' or is_active = true))
  or exists (select 1 from public.admin_users au where au.user_id = auth.uid())
);

create or replace function public.get_my_buy_request_status()
returns table(property_id text, is_active boolean)
language sql stable security definer set search_path = public
as $$
  select p.id::text, p.is_active
  from public.properties p
  where auth.uid() is not null
    and p.owner_id = auth.uid()
    and p.type = 'خرید';
$$;
revoke all on function public.get_my_buy_request_status() from public, anon;
grant execute on function public.get_my_buy_request_status() to authenticated;

create or replace function public.set_my_buy_request_active(p_property_id text, p_is_active boolean)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare v_updated_id text;
begin
  if auth.uid() is null then
    raise exception 'برای تغییر وضعیت ابتدا وارد حساب کاربری شوید';
  end if;
  update public.properties p
     set is_active = coalesce(p_is_active, true)
   where p.id::text = p_property_id
     and p.owner_id = auth.uid()
     and p.type = 'خرید'
     and p.approval_status = 'approved'
   returning p.id::text into v_updated_id;
  if v_updated_id is null then
    raise exception 'این تقاضا پیدا نشد یا متعلق به حساب شما نیست';
  end if;
  return true;
end;
$$;
revoke all on function public.set_my_buy_request_active(text, boolean) from public, anon;
grant execute on function public.set_my_buy_request_active(text, boolean) to authenticated;
commit;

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

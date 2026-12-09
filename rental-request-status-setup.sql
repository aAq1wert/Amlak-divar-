-- مدیریت وضعیت فعال/غیرفعال تقاضای اجاره توسط صاحب درخواست
-- اجرای امن و قابل تکرار؛ درخواست‌های قبلی بدون مالکیت به کاربر خاصی نسبت داده نمی‌شوند.
alter table public.rental_requests add column if not exists owner_id uuid references auth.users(id) on delete set null;
alter table public.rental_requests add column if not exists is_active boolean not null default true;

drop policy if exists "public can read approved consented rental requests" on public.rental_requests;
create policy "public can read approved active consented rental requests" on public.rental_requests for select to anon, authenticated using (approval_status = 'approved' and public_consent = true and is_active = true);

drop policy if exists "public can submit rental requests" on public.rental_requests;
create policy "members can submit own rental requests" on public.rental_requests for insert to authenticated with check (owner_id = auth.uid() and public_consent = true);

drop policy if exists "owners can read own rental requests" on public.rental_requests;
create policy "owners can read own rental requests" on public.rental_requests for select to authenticated using (owner_id = auth.uid());

create or replace function public.get_my_rental_requests() returns setof public.rental_requests language sql stable security definer set search_path = public as $$ select r.* from public.rental_requests r where auth.uid() is not null and r.owner_id = auth.uid() order by r.created_at desc; $$;

create or replace function public.set_my_rental_request_active(p_request_id text, p_is_active boolean) returns boolean language plpgsql security definer set search_path = public as $$ declare affected integer; begin if auth.uid() is null then raise exception 'برای تغییر وضعیت ابتدا وارد حساب شوید'; end if; update public.rental_requests set is_active = p_is_active where id::text = p_request_id and owner_id = auth.uid(); get diagnostics affected = row_count; if affected = 0 then raise exception 'تقاضا پیدا نشد یا متعلق به این حساب نیست'; end if; return true; end; $$;

revoke all on function public.get_my_rental_requests() from public, anon;
revoke all on function public.set_my_rental_request_active(text, boolean) from public, anon;
grant execute on function public.get_my_rental_requests() to authenticated;
grant execute on function public.set_my_rental_request_active(text, boolean) to authenticated;

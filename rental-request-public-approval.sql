-- انتشار عمومی تقاضای اجاره فقط با رضایت متقاضی و تأیید مدیر
-- این مهاجرت داده‌های قبلی را حذف نمی‌کند.

alter table public.rental_requests add column if not exists province text;
alter table public.rental_requests add column if not exists public_consent boolean not null default false;
alter table public.rental_requests add column if not exists approval_status text not null default 'pending';

create index if not exists rental_requests_public_approved_idx
on public.rental_requests(approval_status, created_at desc)
where public_consent = true;

alter table public.rental_requests enable row level security;

grant insert, select on public.rental_requests to anon, authenticated;
grant update on public.rental_requests to authenticated;

drop policy if exists "public can submit rental requests" on public.rental_requests;
create policy "public can submit rental requests" on public.rental_requests
for insert to anon, authenticated
with check (public_consent = true);

drop policy if exists "public can read approved consented rental requests" on public.rental_requests;
create policy "public can read approved consented rental requests" on public.rental_requests
for select to anon, authenticated
using (approval_status = 'approved' and public_consent = true);

drop policy if exists "admins can read rental requests" on public.rental_requests;
create policy "admins can read rental requests" on public.rental_requests
for select to authenticated
using (exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

drop policy if exists "admins can update rental requests" on public.rental_requests;
create policy "admins can update rental requests" on public.rental_requests
for update to authenticated
using (exists (select 1 from public.admin_users au where au.user_id = auth.uid()))
with check (exists (select 1 from public.admin_users au where au.user_id = auth.uid()));

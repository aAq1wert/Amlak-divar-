-- راه‌اندازی پرداخت کارت‌به‌کارت رَسا ملک
-- اگر جدول از اجرای قبلی با property_id از نوع uuid باقی مانده باشد،
-- فقط وقتی خالی است نوع ستون را به bigint تبدیل می‌کنیم.
do $migration$
declare
  v_type text;
  v_rows bigint;
begin
  if to_regclass('public.payment_submissions') is not null then
    select data_type into v_type
    from information_schema.columns
    where table_schema='public'
      and table_name='payment_submissions'
      and column_name='property_id';

    if v_type = 'uuid' then
      execute 'select count(*) from public.payment_submissions' into v_rows;
      if v_rows > 0 then
        raise exception 'جدول payment_submissions دارای رکورد قدیمی است؛ قبل از تبدیل باید رکوردها بررسی شوند.';
      end if;
      alter table public.payment_submissions
        drop constraint if exists payment_submissions_property_id_fkey;
      alter table public.payment_submissions
        alter column property_id type bigint
        using property_id::text::bigint;
    end if;
  end if;
end;
$migration$;

-- این فایل را یک بار در Supabase > SQL Editor اجرا کنید.
create table if not exists public.payment_submissions (
 id uuid primary key default gen_random_uuid(),
 property_id bigint not null references public.properties(id) on delete cascade,
 amount integer not null check (amount = 30000),
 receipt_path text not null,
 reference text,
 status text not null default 'pending' check (status in ('pending','approved','rejected')),
 created_at timestamptz not null default now()
);
do $fk$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='payment_submissions_property_id_fkey'
      and conrelid='public.payment_submissions'::regclass
  ) then
    alter table public.payment_submissions
      add constraint payment_submissions_property_id_fkey
      foreign key (property_id) references public.properties(id) on delete cascade;
  end if;
end;
$fk$;
create index if not exists payment_submissions_status_created_idx on public.payment_submissions(status,created_at desc);
create unique index if not exists one_pending_payment_per_property on public.payment_submissions(property_id) where status='pending';
alter table public.payment_submissions enable row level security;
grant insert on public.payment_submissions to anon, authenticated;
grant select on public.payment_submissions to authenticated;
create or replace function public.is_pending_property(p_property_id bigint)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.properties where id=p_property_id and approval_status='pending');
$$;
revoke all on function public.is_pending_property(bigint) from public;
grant execute on function public.is_pending_property(bigint) to anon,authenticated;
drop policy if exists "public can submit payment receipts" on public.payment_submissions;
create policy "public can submit payment receipts" on public.payment_submissions
 for insert to anon, authenticated
 with check (amount=30000 and status='pending' and public.is_pending_property(property_id));
drop policy if exists "admins can read payment submissions" on public.payment_submissions;
create policy "admins can read payment submissions" on public.payment_submissions
 for select to authenticated
 using (exists(select 1 from public.admin_users au where au.user_id=auth.uid()));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('payment-receipts','payment-receipts',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp','application/pdf'];
drop policy if exists "public can upload payment receipts" on storage.objects;
create policy "public can upload payment receipts" on storage.objects
 for insert to anon,authenticated with check(bucket_id='payment-receipts');
drop policy if exists "admins can read payment receipts" on storage.objects;
create policy "admins can read payment receipts" on storage.objects
 for select to authenticated using(bucket_id='payment-receipts' and exists(select 1 from public.admin_users au where au.user_id=auth.uid()));
create or replace function public.admin_review_property_payment(p_payment_id uuid,p_approve boolean)
returns void language plpgsql security definer set search_path=public as $$
declare v_property_id bigint;
begin
 if auth.uid() is null or not exists(select 1 from public.admin_users au where au.user_id=auth.uid()) then
  raise exception 'اجازه انجام این عملیات را ندارید';
 end if;
 select property_id into v_property_id from public.payment_submissions where id=p_payment_id and status='pending' for update;
 if v_property_id is null then raise exception 'پرداخت پیدا نشد یا قبلاً بررسی شده است'; end if;
 if p_approve then
  update public.payment_submissions set status='approved' where id=p_payment_id;
  update public.properties set approval_status='approved' where id=v_property_id and approval_status='pending';
 else
  update public.payment_submissions set status='rejected' where id=p_payment_id;
 end if;
end; $$;
revoke all on function public.admin_review_property_payment(uuid,boolean) from public;
grant execute on function public.admin_review_property_payment(uuid,boolean) to authenticated;

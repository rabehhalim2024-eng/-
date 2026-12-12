-- ============================================================================
--  Al-Matjar SaaS Platform — Complete Supabase Setup SQL
--  Run this entire script once in Supabase -> SQL Editor -> New Query
-- ============================================================================

create extension if not exists pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. Core Tables
-- ----------------------------------------------------------------------------

create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  owner_id uuid references auth.users(id) on delete set null,
  plan_id text default 'starter',
  plan_name text default 'الأساسية',
  cycle text default 'free_trial',
  status text not null default 'trial',
  trial_ends_at timestamptz not null default (now() + interval '30 days'),
  subscription_ends_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text,
  email text,
  role text not null default 'customer',
  store_id uuid references public.stores(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists profiles_email_idx on public.profiles (lower(email));
create index if not exists profiles_store_idx on public.profiles (store_id);

-- Store-scoped JSON tables
create table if not exists public.products (
  id text not null default gen_random_uuid()::text,
  store_id uuid not null references public.stores(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

create table if not exists public.categories (
  id text not null default gen_random_uuid()::text,
  store_id uuid not null references public.stores(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

create table if not exists public.sliders (
  id text not null default gen_random_uuid()::text,
  store_id uuid not null references public.stores(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

create table if not exists public.orders (
  id text not null default gen_random_uuid()::text,
  store_id uuid not null references public.stores(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

create table if not exists public.activities (
  id text not null default gen_random_uuid()::text,
  store_id uuid not null references public.stores(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

create table if not exists public.tracking (
  id text not null,
  store_id uuid not null references public.stores(id) on delete cascade,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

create table if not exists public.config (
  store_id uuid not null references public.stores(id) on delete cascade,
  key text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (store_id, key)
);

create table if not exists public.platform_config (
  key text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.subscription_requests (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  plan_id text,
  plan_name text,
  cycle text not null default 'monthly',
  note text,
  status text not null default 'pending',
  created_at timestamptz not null default now(),
  handled_at timestamptz
);

-- ----------------------------------------------------------------------------
-- 2. Auth User -> Profile Sync Trigger
-- ----------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_owner_email text := 'cybereco777@gmail.com';
  v_role text := case when lower(new.email) = lower(v_owner_email) then 'owner' else 'customer' end;
begin
  insert into public.profiles (id, name, email, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
    lower(new.email),
    v_role
  )
  on conflict (id) do update
    set email = excluded.email,
        name = coalesce(nullif(public.profiles.name, ''), excluded.name),
        role = case when lower(excluded.email) = lower(v_owner_email) then 'owner' else public.profiles.role end;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill existing auth users & promote owner email automatically
update auth.users
set email_confirmed_at = coalesce(email_confirmed_at, now())
where lower(email) = lower('cybereco777@gmail.com');

insert into public.profiles (id, name, email, role)
select
  u.id,
  coalesce(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', split_part(u.email, '@', 1)),
  lower(u.email),
  case when lower(u.email) = lower('cybereco777@gmail.com') then 'owner' else 'customer' end
from auth.users u
on conflict (id) do update
  set email = excluded.email,
      role = case
        when lower(excluded.email) = lower('cybereco777@gmail.com') then 'owner'
        else public.profiles.role
      end;

-- ----------------------------------------------------------------------------
-- 3. Security Helper Functions
-- ----------------------------------------------------------------------------

create or replace function public.is_platform_owner()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'owner'
  );
$$;

create or replace function public.is_platform_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role in ('owner', 'admin')
  );
$$;

create or replace function public.can_manage_store(p_store uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_platform_staff()
  or exists (
    select 1 from public.profiles
    where id = auth.uid() and store_id = p_store and role in ('merchant', 'staff')
  )
  or exists (
    select 1 from public.stores
    where id = p_store and owner_id = auth.uid()
  );
$$;

-- ----------------------------------------------------------------------------
-- 4. Row Level Security (RLS)
-- ----------------------------------------------------------------------------

alter table public.stores enable row level security;
alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.categories enable row level security;
alter table public.sliders enable row level security;
alter table public.orders enable row level security;
alter table public.activities enable row level security;
alter table public.tracking enable row level security;
alter table public.config enable row level security;
alter table public.platform_config enable row level security;
alter table public.subscription_requests enable row level security;

-- stores
drop policy if exists "stores_select_public" on public.stores;
create policy "stores_select_public" on public.stores for select using (true);
drop policy if exists "stores_manage_staff" on public.stores;
create policy "stores_manage_staff" on public.stores for all using (public.is_platform_staff()) with check (public.is_platform_staff());

-- profiles (authenticated users only; non-staff cannot alter role or store_id)
drop policy if exists "profiles_select_auth" on public.profiles;
create policy "profiles_select_auth" on public.profiles for select using (
  auth.uid() is not null and (
    id = auth.uid()
    or public.is_platform_staff()
    or (store_id is not null and public.can_manage_store(store_id))
  )
);
drop policy if exists "profiles_update_self_or_staff" on public.profiles;
create policy "profiles_update_self_or_staff" on public.profiles for update using (
  id = auth.uid() or public.is_platform_staff()
) with check (
  public.is_platform_staff()
  or (
    id = auth.uid()
    and role = (select p.role from public.profiles p where p.id = auth.uid())
    and store_id is not distinct from (select p.store_id from public.profiles p where p.id = auth.uid())
  )
);

-- products, categories, sliders: public read, store manager write
drop policy if exists "products_select_all" on public.products;
create policy "products_select_all" on public.products for select using (true);
drop policy if exists "products_manage" on public.products;
create policy "products_manage" on public.products for all using (public.can_manage_store(store_id)) with check (public.can_manage_store(store_id));

drop policy if exists "categories_select_all" on public.categories;
create policy "categories_select_all" on public.categories for select using (true);
drop policy if exists "categories_manage" on public.categories;
create policy "categories_manage" on public.categories for all using (public.can_manage_store(store_id)) with check (public.can_manage_store(store_id));

drop policy if exists "sliders_select_all" on public.sliders;
create policy "sliders_select_all" on public.sliders for select using (true);
drop policy if exists "sliders_manage" on public.sliders;
create policy "sliders_manage" on public.sliders for all using (public.can_manage_store(store_id)) with check (public.can_manage_store(store_id));

-- orders: public insert only for active/trial stores, store manager read/update/delete
drop policy if exists "orders_insert_public" on public.orders;
create policy "orders_insert_public" on public.orders for insert with check (
  exists (select 1 from public.stores s where s.id = store_id and s.status in ('trial', 'active'))
);
drop policy if exists "orders_manage" on public.orders;
create policy "orders_manage" on public.orders for select using (public.can_manage_store(store_id));
drop policy if exists "orders_update_manage" on public.orders;
create policy "orders_update_manage" on public.orders for update using (public.can_manage_store(store_id)) with check (public.can_manage_store(store_id));
drop policy if exists "orders_delete_manage" on public.orders;
create policy "orders_delete_manage" on public.orders for delete using (public.can_manage_store(store_id));

-- tracking: public insert for active/trial stores & hashed lookup select, manager full access
drop policy if exists "tracking_select_public" on public.tracking;
create policy "tracking_select_public" on public.tracking for select using (true);
drop policy if exists "tracking_insert_public" on public.tracking;
create policy "tracking_insert_public" on public.tracking for insert with check (
  exists (select 1 from public.stores s where s.id = store_id and s.status in ('trial', 'active'))
);
drop policy if exists "tracking_manage" on public.tracking;
create policy "tracking_manage" on public.tracking for update using (public.can_manage_store(store_id)) with check (public.can_manage_store(store_id));
drop policy if exists "tracking_delete_manage" on public.tracking;
create policy "tracking_delete_manage" on public.tracking for delete using (public.can_manage_store(store_id));

-- activities: public insert for active/trial stores, manager read/delete
drop policy if exists "activities_insert_public" on public.activities;
create policy "activities_insert_public" on public.activities for insert with check (
  exists (select 1 from public.stores s where s.id = store_id and s.status in ('trial', 'active'))
);
drop policy if exists "activities_select_manage" on public.activities;
create policy "activities_select_manage" on public.activities for select using (public.can_manage_store(store_id));
drop policy if exists "activities_delete_manage" on public.activities;
create policy "activities_delete_manage" on public.activities for delete using (public.can_manage_store(store_id));

-- config: public read (except delivery tokens protected in app), manager write
drop policy if exists "config_select_public" on public.config;
create policy "config_select_public" on public.config for select using (
  key <> 'delivery' or public.can_manage_store(store_id)
);
drop policy if exists "config_manage" on public.config;
create policy "config_manage" on public.config for all using (public.can_manage_store(store_id)) with check (public.can_manage_store(store_id));

-- platform_config: public read, strictly platform staff write
drop policy if exists "platform_config_select_all" on public.platform_config;
create policy "platform_config_select_all" on public.platform_config for select using (true);
drop policy if exists "platform_config_manage" on public.platform_config;
create policy "platform_config_manage" on public.platform_config for all using (
  public.is_platform_staff()
) with check (
  public.is_platform_staff()
);

-- subscription_requests
drop policy if exists "sub_requests_select" on public.subscription_requests;
create policy "sub_requests_select" on public.subscription_requests for select using (
  public.is_platform_staff() or public.can_manage_store(store_id)
);
drop policy if exists "sub_requests_manage_owner" on public.subscription_requests;
create policy "sub_requests_manage_owner" on public.subscription_requests for all using (public.is_platform_staff()) with check (public.is_platform_staff());

-- ----------------------------------------------------------------------------
-- 5. RPC Functions
-- ----------------------------------------------------------------------------

create or replace function public.slug_available(p_slug text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_slug text := lower(trim(coalesce(p_slug, '')));
begin
  if v_slug !~ '^[a-z0-9][a-z0-9-]{1,40}$' then
    return false;
  end if;
  return not exists (select 1 from public.stores where slug = v_slug);
end;
$$;

create or replace function public.register_merchant(p_name text, p_slug text)
returns public.stores
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.profiles;
  v_slug text := lower(trim(coalesce(p_slug, '')));
  v_name text := trim(coalesce(p_name, ''));
  v_store public.stores;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if length(v_name) < 2 then
    raise exception 'invalid_store_name';
  end if;
  if v_slug !~ '^[a-z0-9][a-z0-9-]{1,40}$' then
    raise exception 'invalid_slug';
  end if;

  select * into v_profile from public.profiles where id = v_uid;
  if v_profile.role in ('owner', 'admin', 'staff') then
    raise exception 'staff_cannot_own_store';
  end if;
  if v_profile.store_id is not null or exists (select 1 from public.stores where owner_id = v_uid) then
    raise exception 'store_exists';
  end if;
  if exists (select 1 from public.stores where slug = v_slug) then
    raise exception 'slug_taken';
  end if;

  insert into public.stores (slug, name, owner_id, plan_id, plan_name, cycle, status, trial_ends_at)
  values (v_slug, v_name, v_uid, 'starter', 'الأساسية', 'free_trial', 'trial', now() + interval '30 days')
  returning * into v_store;

  update public.profiles
  set role = 'merchant', store_id = v_store.id
  where id = v_uid;

  return v_store;
end;
$$;

create or replace function public.admin_create_store_for_user(
  p_user uuid,
  p_name text,
  p_slug text,
  p_trial_days int default 30
)
returns public.stores
language plpgsql
security definer
set search_path = public
as $$
declare
  v_slug text := lower(trim(coalesce(p_slug, '')));
  v_name text := trim(coalesce(p_name, ''));
  v_days int := greatest(1, coalesce(p_trial_days, 30));
  v_store public.stores;
begin
  if not public.is_platform_staff() then
    raise exception 'only_owner';
  end if;
  if length(v_name) < 2 then
    raise exception 'invalid_store_name';
  end if;
  if v_slug !~ '^[a-z0-9][a-z0-9-]{1,40}$' then
    raise exception 'invalid_slug';
  end if;
  if exists (select 1 from public.stores where slug = v_slug) then
    raise exception 'slug_taken';
  end if;

  insert into public.stores (slug, name, owner_id, plan_id, plan_name, cycle, status, trial_ends_at)
  values (v_slug, v_name, p_user, 'starter', 'الأساسية', 'free_trial', 'trial', now() + make_interval(days => v_days))
  returning * into v_store;

  update public.profiles
  set role = 'merchant', store_id = v_store.id
  where id = p_user;

  return v_store;
end;
$$;

create or replace function public.set_store_subscription(
  p_store uuid,
  p_status text,
  p_plan_id text default null,
  p_plan_name text default null,
  p_cycle text default null,
  p_ends_at timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_platform_staff() then
    raise exception 'only_owner';
  end if;

  update public.stores
  set
    status = coalesce(p_status, status),
    plan_id = coalesce(p_plan_id, plan_id),
    plan_name = coalesce(p_plan_name, plan_name),
    cycle = coalesce(p_cycle, cycle),
    subscription_ends_at = case
      when p_status = 'active' then coalesce(p_ends_at, now() + interval '1 month')
      when p_status = 'suspended' then subscription_ends_at
      else p_ends_at
    end
  where id = p_store;
end;
$$;

create or replace function public.extend_store_trial(p_store uuid, p_days int)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_days int := greatest(1, coalesce(p_days, 5));
begin
  if not public.is_platform_staff() then
    raise exception 'only_owner';
  end if;

  update public.stores
  set
    trial_ends_at = greatest(coalesce(trial_ends_at, now()), now()) + make_interval(days => v_days),
    status = case when status = 'expired' then 'trial' else status end
  where id = p_store;
end;
$$;

create or replace function public.apply_referral_bonus(
  p_referrer_slug text,
  p_new_store_id uuid,
  p_days int default 5
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ref_slug text := lower(trim(coalesce(p_referrer_slug, '')));
  v_ref_store public.stores;
  v_new_store public.stores;
  v_days int := least(5, greatest(1, coalesce(p_days, 5)));
  v_existing jsonb;
  v_entry jsonb;
begin
  if auth.uid() is null then
    return;
  end if;

  -- Caller must own the newly created store
  select * into v_new_store from public.stores where id = p_new_store_id and owner_id = auth.uid() limit 1;
  if v_new_store.id is null then
    return;
  end if;

  select * into v_ref_store from public.stores where slug = v_ref_slug limit 1;
  if v_ref_store.id is null or v_ref_store.id = v_new_store.id then
    return;
  end if;

  select coalesce(data, '[]'::jsonb) into v_existing
  from public.platform_config
  where key = 'referrals'
  limit 1;

  if v_existing is null then
    v_existing := '[]'::jsonb;
  end if;

  -- Prevent duplicate referral bonuses for the same referred store
  if exists (
    select 1 from jsonb_array_elements(v_existing) el
    where el->>'referredStoreId' = v_new_store.id::text
  ) then
    return;
  end if;

  update public.stores
  set
    trial_ends_at = greatest(coalesce(trial_ends_at, now()), now()) + make_interval(days => v_days),
    subscription_ends_at = case
      when subscription_ends_at is not null and subscription_ends_at > now()
        then subscription_ends_at + make_interval(days => v_days)
      else subscription_ends_at
    end
  where id = v_ref_store.id;

  v_entry := jsonb_build_object(
    'id', 'ref-' || extract(epoch from now())::bigint::text || '-' || left(v_new_store.id::text, 6),
    'referrerCode', v_ref_store.slug,
    'referredStoreId', v_new_store.id::text,
    'referredStoreName', v_new_store.name,
    'referredStoreSlug', v_new_store.slug,
    'bonusDays', v_days,
    'status', 'credited',
    'createdAt', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
  );

  insert into public.platform_config (key, data, updated_at)
  values ('referrals', jsonb_build_array(v_entry), now())
  on conflict (key) do update
    set data = jsonb_build_array(v_entry) || coalesce(public.platform_config.data, '[]'::jsonb),
        updated_at = now();
end;
$$;

create or replace function public.add_store_member_by_email(
  p_store uuid,
  p_email text,
  p_role text,
  p_name text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_target public.profiles;
begin
  if not public.can_manage_store(p_store) then
    raise exception 'not_authorized';
  end if;
  select * into v_target from public.profiles where lower(email) = lower(trim(p_email)) limit 1;
  if v_target.id is null then
    raise exception 'user_not_found';
  end if;
  if v_target.role in ('owner', 'admin') then
    raise exception 'protected_user';
  end if;

  update public.profiles
  set
    store_id = p_store,
    role = case when p_role in ('merchant', 'staff') then p_role else 'staff' end,
    name = coalesce(nullif(trim(coalesce(p_name, '')), ''), name)
  where id = v_target.id;
end;
$$;

create or replace function public.set_store_member(
  p_user uuid,
  p_store uuid,
  p_role text,
  p_name text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.can_manage_store(p_store) then
    raise exception 'not_authorized';
  end if;

  update public.profiles
  set
    store_id = p_store,
    role = case when p_role in ('merchant', 'staff') then p_role else 'staff' end,
    name = coalesce(nullif(trim(coalesce(p_name, '')), ''), name)
  where id = p_user and role not in ('owner', 'admin');
end;
$$;

create or replace function public.remove_store_member(p_user uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_target public.profiles;
begin
  select * into v_target from public.profiles where id = p_user;
  if v_target.id is null then
    raise exception 'user_not_found';
  end if;
  if v_target.id = auth.uid() then
    raise exception 'cannot_modify_self';
  end if;
  if v_target.role in ('owner', 'admin') then
    raise exception 'protected_user';
  end if;
  if not public.can_manage_store(v_target.store_id) then
    raise exception 'not_authorized';
  end if;

  update public.profiles
  set role = 'customer', store_id = null
  where id = p_user;
end;
$$;

create or replace function public.set_platform_role(p_user uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_platform_owner() then
    raise exception 'only_owner';
  end if;
  if p_user = auth.uid() then
    raise exception 'cannot_modify_self';
  end if;
  if p_role not in ('owner', 'admin', 'customer') then
    raise exception 'invalid_role';
  end if;

  update public.profiles
  set role = p_role
  where id = p_user;
end;
$$;

create or replace function public.create_subscription_request(
  p_plan_id text default null,
  p_plan_name text default null,
  p_cycle text default 'monthly',
  p_note text default null
)
returns public.subscription_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_profile public.profiles;
  v_req public.subscription_requests;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;
  select * into v_profile from public.profiles where id = auth.uid();
  if v_profile.store_id is null or v_profile.role <> 'merchant' then
    raise exception 'not_merchant';
  end if;
  if p_cycle not in ('monthly', 'yearly', 'free_trial') then
    raise exception 'invalid_cycle';
  end if;

  insert into public.subscription_requests (store_id, plan_id, plan_name, cycle, note, status)
  values (v_profile.store_id, p_plan_id, p_plan_name, p_cycle, p_note, 'pending')
  returning * into v_req;

  return v_req;
end;
$$;

create or replace function public.approve_subscription_request(p_request uuid, p_months int default 1)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.subscription_requests;
  v_months int := greatest(1, coalesce(p_months, 1));
begin
  if not public.is_platform_staff() then
    raise exception 'only_owner';
  end if;
  select * into v_req from public.subscription_requests where id = p_request;
  if v_req.id is null then
    raise exception 'request_not_found';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'already_handled';
  end if;

  update public.subscription_requests
  set status = 'approved', handled_at = now()
  where id = p_request;

  update public.stores
  set
    status = 'active',
    plan_id = coalesce(v_req.plan_id, plan_id),
    plan_name = coalesce(v_req.plan_name, plan_name),
    cycle = coalesce(v_req.cycle, cycle),
    subscription_ends_at = greatest(coalesce(subscription_ends_at, now()), now()) + make_interval(months => v_months)
  where id = v_req.store_id;
end;
$$;

create or replace function public.reject_subscription_request(p_request uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.subscription_requests;
begin
  if not public.is_platform_staff() then
    raise exception 'only_owner';
  end if;
  select * into v_req from public.subscription_requests where id = p_request;
  if v_req.id is null then
    raise exception 'request_not_found';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'already_handled';
  end if;

  update public.subscription_requests
  set status = 'rejected', handled_at = now()
  where id = p_request;
end;
$$;

-- ----------------------------------------------------------------------------
-- 6. Storage Bucket for Media (Images & Videos)
-- ----------------------------------------------------------------------------

insert into storage.buckets (id, name, public)
values ('media', 'media', true)
on conflict (id) do update set public = true;

drop policy if exists "media_public_read" on storage.objects;
create policy "media_public_read" on storage.objects
  for select using (bucket_id = 'media');

drop policy if exists "media_auth_upload" on storage.objects;
create policy "media_auth_upload" on storage.objects
  for insert with check (bucket_id = 'media' and auth.role() = 'authenticated');

drop policy if exists "media_auth_update" on storage.objects;
create policy "media_auth_update" on storage.objects
  for update using (bucket_id = 'media' and auth.role() = 'authenticated');

drop policy if exists "media_auth_delete" on storage.objects;
create policy "media_auth_delete" on storage.objects
  for delete using (bucket_id = 'media' and auth.role() = 'authenticated');

-- ----------------------------------------------------------------------------
-- 7. Realtime Publication
-- ----------------------------------------------------------------------------

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'orders'
  ) then
    alter publication supabase_realtime add table public.orders;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'activities'
  ) then
    alter publication supabase_realtime add table public.activities;
  end if;
end;
$$;

-- ============================================================================
--  8. Platform Owner Auto-Sync (cybereco777@gmail.com)
-- ============================================================================
select id, email, role
from public.profiles
where lower(email) = lower('cybereco777@gmail.com');


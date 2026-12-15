-- NudgeDock Stage 1: secure multi-tenant foundation.
-- Review and apply only in a dedicated Supabase project.
-- Never put a service-role/secret key in browser code.

create extension if not exists pgcrypto;

create table if not exists public.businesses (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 120),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.business_members (
  business_id uuid not null references public.businesses(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'owner' check (role in ('owner', 'admin', 'member')),
  created_at timestamptz not null default now(),
  primary key (business_id, user_id)
);

create table if not exists public.quotes (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  customer_name text not null check (char_length(trim(customer_name)) between 1 and 160),
  job_description text not null check (char_length(trim(job_description)) between 1 and 500),
  amount_pence bigint not null check (amount_pence >= 0),
  currency text not null default 'GBP' check (currency = 'GBP'),
  follow_up_on date,
  status text not null default 'open' check (status in ('open', 'followed_up', 'won', 'lost')),
  last_followed_up_at timestamptz,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists quotes_business_status_idx on public.quotes (business_id, status);
create index if not exists quotes_business_follow_up_idx on public.quotes (business_id, follow_up_on)
  where status in ('open', 'followed_up');

create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists businesses_set_updated_at on public.businesses;
create trigger businesses_set_updated_at before update on public.businesses
for each row execute function public.set_updated_at();

drop trigger if exists quotes_set_updated_at on public.quotes;
create trigger quotes_set_updated_at before update on public.quotes
for each row execute function public.set_updated_at();

-- SECURITY DEFINER helpers avoid recursive RLS checks on business_members.
create or replace function public.is_business_member(target_business_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.business_members m
    where m.business_id = target_business_id
      and m.user_id = (select auth.uid())
  );
$$;

create or replace function public.has_business_role(target_business_id uuid, allowed_roles text[])
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.business_members m
    where m.business_id = target_business_id
      and m.user_id = (select auth.uid())
      and m.role = any(allowed_roles)
  );
$$;

revoke all on function public.is_business_member(uuid) from public;
revoke all on function public.has_business_role(uuid, text[]) from public;
grant execute on function public.is_business_member(uuid) to authenticated;
grant execute on function public.has_business_role(uuid, text[]) to authenticated;

-- Create the creator's owner membership atomically with each business.
create or replace function public.add_business_creator_as_owner()
returns trigger language plpgsql security definer
set search_path = ''
as $$
begin
  insert into public.business_members (business_id, user_id, role)
  values (new.id, new.created_by, 'owner')
  on conflict (business_id, user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists businesses_add_creator_owner on public.businesses;
create trigger businesses_add_creator_owner after insert on public.businesses
for each row execute function public.add_business_creator_as_owner();

alter table public.businesses enable row level security;
alter table public.business_members enable row level security;
alter table public.quotes enable row level security;

drop policy if exists "members can view same business memberships" on public.business_members;
create policy "members can view same business memberships"
on public.business_members for select to authenticated
using (public.is_business_member(business_id));

drop policy if exists "members can view their businesses" on public.businesses;
create policy "members can view their businesses"
on public.businesses for select to authenticated
using (public.is_business_member(id));

drop policy if exists "authenticated users can create a business for themselves" on public.businesses;
create policy "authenticated users can create a business for themselves"
on public.businesses for insert to authenticated
with check (created_by = (select auth.uid()));

drop policy if exists "owners and admins can update their business" on public.businesses;
create policy "owners and admins can update their business"
on public.businesses for update to authenticated
using (public.has_business_role(id, array['owner', 'admin']))
with check (public.has_business_role(id, array['owner', 'admin']));

drop policy if exists "business members can view quotes" on public.quotes;
create policy "business members can view quotes"
on public.quotes for select to authenticated
using (public.is_business_member(business_id));

drop policy if exists "business members can add quotes" on public.quotes;
create policy "business members can add quotes"
on public.quotes for insert to authenticated
with check (
  created_by = (select auth.uid())
  and public.is_business_member(business_id)
);

drop policy if exists "business members can update quotes" on public.quotes;
create policy "business members can update quotes"
on public.quotes for update to authenticated
using (public.is_business_member(business_id))
with check (public.is_business_member(business_id));

drop policy if exists "business owners and admins can delete quotes" on public.quotes;
create policy "business owners and admins can delete quotes"
on public.quotes for delete to authenticated
using (public.has_business_role(business_id, array['owner', 'admin']));

-- Explicit SQL privileges are separate from RLS policies.
revoke all on table public.businesses from anon;
revoke all on table public.business_members from anon;
revoke all on table public.quotes from anon;

grant select, insert, update on table public.businesses to authenticated;
grant select on table public.business_members to authenticated;
grant select, insert, update, delete on table public.quotes to authenticated;


-- Create a business using the authenticated JWT identity, without relying on
-- a browser-supplied created_by value. The function explicitly rejects anon calls.
create or replace function public.create_business_for_current_user(business_name text)
returns table (id uuid, name text)
language plpgsql
security definer
set search_path = ''
as $
declare
  current_user_id uuid := auth.uid();
begin
  if current_user_id is null then
    raise exception 'A valid signed-in user session is required';
  end if;

  if business_name is null or char_length(trim(business_name)) < 1
     or char_length(trim(business_name)) > 120 then
    raise exception 'Business name must be between 1 and 120 characters';
  end if;

  return query
    insert into public.businesses (name, created_by)
    values (trim(business_name), current_user_id)
    returning businesses.id, businesses.name;
end;
$;

revoke all on function public.create_business_for_current_user(text) from public;
grant execute on function public.create_business_for_current_user(text) to authenticated;

-- No anon/public policies are created. Test with two unrelated accounts
-- before any real customer information is entered.

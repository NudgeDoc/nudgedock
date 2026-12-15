-- NudgeDock Stage 1: secure multi-tenant foundation
-- Apply this migration to a NEW Supabase project after reviewing it.
-- Do not put service-role keys in browser code.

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
returns trigger
language plpgsql
set search_path = ''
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

-- Create the creator's owner membership atomically with each business.
create or replace function public.add_business_creator_as_owner()
returns trigger
language plpgsql
security definer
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

-- Membership rows are visible only to the member themselves and fellow
-- members of the same business. Users cannot grant themselves membership.
drop policy if exists "members can view same business memberships" on public.business_members;
create policy "members can view same business memberships"
on public.business_members for select to authenticated
using (
  exists (
    select 1 from public.business_members mine
    where mine.business_id = business_members.business_id
      and mine.user_id = (select auth.uid())
  )
);

drop policy if exists "members can view their businesses" on public.businesses;
create policy "members can view their businesses"
on public.businesses for select to authenticated
using (
  exists (
    select 1 from public.business_members m
    where m.business_id = businesses.id and m.user_id = (select auth.uid())
  )
);

drop policy if exists "authenticated users can create a business for themselves" on public.businesses;
create policy "authenticated users can create a business for themselves"
on public.businesses for insert to authenticated
with check (created_by = (select auth.uid()));

drop policy if exists "owners and admins can update their business" on public.businesses;
create policy "owners and admins can update their business"
on public.businesses for update to authenticated
using (
  exists (
    select 1 from public.business_members m
    where m.business_id = businesses.id
      and m.user_id = (select auth.uid())
      and m.role in ('owner', 'admin')
  )
)
with check (
  exists (
    select 1 from public.business_members m
    where m.business_id = businesses.id
      and m.user_id = (select auth.uid())
      and m.role in ('owner', 'admin')
  )
);

drop policy if exists "business members can view quotes" on public.quotes;
create policy "business members can view quotes"
on public.quotes for select to authenticated
using (
  exists (
    select 1 from public.business_members m
    where m.business_id = quotes.business_id and m.user_id = (select auth.uid())
  )
);

drop policy if exists "business members can add quotes" on public.quotes;
create policy "business members can add quotes"
on public.quotes for insert to authenticated
with check (
  created_by = (select auth.uid())
  and exists (
    select 1 from public.business_members m
    where m.business_id = quotes.business_id and m.user_id = (select auth.uid())
  )
);

drop policy if exists "business members can update quotes" on public.quotes;
create policy "business members can update quotes"
on public.quotes for update to authenticated
using (
  exists (
    select 1 from public.business_members m
    where m.business_id = quotes.business_id and m.user_id = (select auth.uid())
  )
)
with check (
  exists (
    select 1 from public.business_members m
    where m.business_id = quotes.business_id and m.user_id = (select auth.uid())
  )
);

drop policy if exists "business owners and admins can delete quotes" on public.quotes;
create policy "business owners and admins can delete quotes"
on public.quotes for delete to authenticated
using (
  exists (
    select 1 from public.business_members m
    where m.business_id = quotes.business_id
      and m.user_id = (select auth.uid())
      and m.role in ('owner', 'admin')
  )
);

-- No public/anon policies are created. Keep service-role credentials server-side.

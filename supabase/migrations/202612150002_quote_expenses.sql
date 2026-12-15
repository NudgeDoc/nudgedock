-- NudgeDock Stage 2: job costs for won quotes.
-- Run once in the Supabase SQL Editor for the NudgeDock project.
-- Costs are stored in integer pence and scoped to the quote's business.

alter table public.quotes
  add constraint quotes_id_business_id_unique unique (id, business_id);

create table if not exists public.quote_expenses (
  id uuid primary key default gen_random_uuid(),
  quote_id uuid not null,
  business_id uuid not null,
  category text not null check (category in ('materials', 'wages', 'fuel', 'other')),
  description text not null default '' check (char_length(description) <= 240),
  amount_pence bigint not null check (amount_pence > 0),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint quote_expenses_quote_business_fk
    foreign key (quote_id, business_id)
    references public.quotes(id, business_id)
    on delete cascade
);

create index if not exists quote_expenses_business_quote_idx
  on public.quote_expenses (business_id, quote_id, created_at);

alter table public.quote_expenses enable row level security;

drop policy if exists "business members can view quote expenses" on public.quote_expenses;
create policy "business members can view quote expenses"
on public.quote_expenses for select to authenticated
using (public.is_business_member(business_id));

drop policy if exists "business members can add quote expenses" on public.quote_expenses;
create policy "business members can add quote expenses"
on public.quote_expenses for insert to authenticated
with check (
  created_by = (select auth.uid())
  and public.is_business_member(business_id)
);

drop policy if exists "business members can update quote expenses" on public.quote_expenses;
create policy "business members can update quote expenses"
on public.quote_expenses for update to authenticated
using (public.is_business_member(business_id))
with check (public.is_business_member(business_id));

drop policy if exists "business owners and admins can delete quote expenses" on public.quote_expenses;
create policy "business owners and admins can delete quote expenses"
on public.quote_expenses for delete to authenticated
using (public.has_business_role(business_id, array['owner', 'admin']));

revoke all on table public.quote_expenses from anon;
grant select, insert, update, delete on table public.quote_expenses to authenticated;

-- NudgeDock fix: grant the signed-in app the table privileges its RLS policies control.
-- This does not bypass row-level security; the existing RLS policies still apply.
revoke all on table public.businesses from anon;
revoke all on table public.business_members from anon;
revoke all on table public.quotes from anon;

grant select, insert, update on table public.businesses to authenticated;
grant select on table public.business_members to authenticated;
grant select, insert, update, delete on table public.quotes to authenticated;

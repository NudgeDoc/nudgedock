# NudgeDock

NudgeDock is a quote follow-up tool for UK trades businesses.

## Current status

- The existing browser-only dashboard remains unchanged on `main`.
- `stage-1-secure-foundation` is a development branch.
- This branch contains an initial Supabase database migration and safe environment-variable template.
- Nothing in this branch is deployed or connected to the live website yet.

## Stage 1: secure foundation

1. Create a dedicated Supabase project for NudgeDock.
2. Review and apply `supabase/migrations/202612150001_initial_schema.sql` in the Supabase SQL editor.
3. Configure authentication, email confirmation, password reset, backups and recovery.
4. Build the app's authenticated Supabase integration.
5. Test isolation using two unrelated test businesses before importing any customer information.

## Data model

- `businesses`: each customer business.
- `business_members`: users and roles within a business.
- `quotes`: quote records owned by a business. Amounts are stored as integer pence.

Row Level Security is enabled on all three tables. Membership helper functions are SECURITY DEFINER functions with a fixed empty search path, avoiding recursive membership-table RLS checks. Owners/admins can update business details and delete quotes.

## Important limitations

This is an initial engineering foundation, not a production-ready service or completed security review. Before launch, test all policies with separate accounts, add rate limiting and audit logging where appropriate, configure backups and recovery, review UK GDPR obligations, publish accurate privacy/terms pages, and perform a security review. Do not use real customer data until those checks are complete.

## Environment variables

See `.env.example`. The public anon/publishable key may be used by a browser client only when Row Level Security is correctly configured. A service-role/secret key must never be included in frontend code or committed to Git.

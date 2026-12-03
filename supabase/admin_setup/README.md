# Super Admin deployment preparation

Do not run against production until the app builds, existing migration history is verified, and a disposable database has passed the checks below.

## Migration sequence

1. admin_access_and_shops.sql
2. admin_monthly_subscriptions.sql
3. admin_lifetime_subscriptions.sql
4. admin_devices.sql
5. admin_license_integration.sql

Generate a single new migration containing the five drafts in order so that the new schema and license RPCs change atomically. Do not generate it twice or edit already-applied migrations.

From repository root, check CLI availability and command flags:

```sh
supabase --version
supabase migration new --help
supabase migration list --help
supabase db push --help
supabase functions deploy --help
```

Create the migration with `supabase migration new super_admin_integration`. Copy the five SQL drafts into the generated file in the listed order, removing only their outer BEGIN and COMMIT statements and wrapping the combined contents in one BEGIN/COMMIT pair. Review the generated diff and commit it before deployment.

## Before applying

- Confirm the linked project is the intended development project, not production.
- Confirm remote migration history matches the repository.
- Confirm both Flutter applications pass flutter analyze and relevant tests.
- Confirm the shared license signer passes Deno tests, including lifetime and monthly payloads.
- Verify existing database constraints, role grants, RLS and private schema permissions against the drafts.
- Back up the target database. Test the complete migration on a disposable database first.
- Verify existing monthly clients still accept version 1 signed licenses. Upgrade devices before issuing lifetime licenses.
- Ensure LICENSE_PRIVATE_KEY already exists in Edge Function secrets and matches the Shopkeeper public verification key. Never put private keys or service credentials into Flutter or Git.

## Controlled deployment

Deploy the updated activate-device, renew-license and issue-offline-license functions to the intended development project first (the signer accepts legacy monthly grants). Run `supabase db push --dry-run` and review the exact migration list. Only then apply with `supabase db push`. Check database advisors and logs. Do not deploy to production until development testing passes.

## Admin bootstrap

Create the administrator in Supabase Auth through the Dashboard. Do not enable public admin registration. Insert the intended non-anonymous Auth user ID into public.super_admins using the trusted SQL Editor. Enroll and verify TOTP on first login. Never grant admin membership to a device identity.

## Acceptance checklist

- Non-admin, anonymous and non-MFA users cannot read or mutate admin data.
- Admin with AAL2 can create/edit shops, record payments, manage devices.
- Monthly expiry follows payment-date anchor, including February and early/late payments.
- Lifetime entitlement has null database expiry. Conversion in either direction preserves payment history.
- Activation code is one-time, expires in 24 hours, and enforces shop/device limits.
- Monthly signed license remains compatible with older payload format.
- Lifetime license verifies on updated client; older revision cannot replace a newer accepted revision.
- Offline import works on Android and Windows; signed file cannot activate a different device.
- Explicit server suspension/revocation persists across restart and blocks new writes. Network failure alone does not block writes.
- Reactivation with a newer verified license restores access where permitted.
- Historical records remain accessible. No destructive reset of shop data.
- Fully disconnected devices cannot receive immediate remote revocation.
- Validate actual cloud sync authorization separately before enabling sync.

Deployment is not complete until these checks pass. This document is preparation, not evidence of a successful migration.

# Paint Shop Lite — dependency audit and implementation checkpoint

Baseline: 1ac1b4af4a8d5c65328e5eedf7c4b68efe5bd41b. Active repository: cuzzytech/paintshop-lite. Only cloud project: aatelgcsegidyoaexger. Original repository and backend must remain untouched.

## Evidence
The existing local schema has 41 tables. Six inspected repositories total 4,899 lines (billing 1,714; reports 1,010; returns 758; expenses 567; khata 540; workers 310). These counts include comments and whitespace and are not a target for arbitrary reduction.

- billing_repository.dart imports LedgerRepository, AccountBalances, KhataAllocations and AccountsService; openDay, openingAccounts, workerOpeningBalance and missing-opening checks must disappear. Save, receipt, held bill and correction contracts need adaptation.
- khata_repository.dart derives balances from ledger entries and financial transactions; replace with confirmed obligations, actual payments, returns/refunds and prior dues. Recovery is not a sale.
- expenses_repository.dart posts ledger entries and separate expense payments; replace with a single paid expense record (amount, description, cash/online, business date). Do not add unpaid expense workflow without approval.
- returns_repository.dart uses account settlement and commission adjustment records. Validate original item quantities, agreed amounts, actual refunds and commission corrections. Do not equate cancellation with a cash refund.
- workers_repository.dart creates/reads financial accounts and balances. Remove these dependencies.
- shop_setup_service.dart creates owner and system accounts during activation. Remove these before dropping local account tables.
- reports_repository.dart contains account balance, daily opening/closing, worker settlement and owner payment logic. Replace with operational summaries from source records.
- navigation/shell_routes.dart and app_destinations.dart expose Accounts; remove route and all references including shortcuts and dashboard actions.
- bill_sync_service.dart supports only fully paid confirmation, rejects unsupported payment/commission patterns, is disabled by default and calls the old sync_confirm_bill RPC. Do not enable until Lite contracts are implemented.
- operation_recorder.dart and durable outbox are useful patterns; adapt payloads and atomicity.
- payment_calculator.dart, printing and existing catalogue UX are reuse candidates, not yet verified compatible.
- apps/super_admin reads shops and subscriptions using old contracts. Align fields, RPCs and security before enabling.
- apps/shopkeeper/test path returned 404; automated test coverage has not been established.

## Schema gaps requiring review before implementation
The new cloud schema contains 28 tables and denies client access pending policies. The initial draft needs contract review: device codes and signed license lifecycle, monthly/lifetime subscription/payment history, catalogue variant dimensions and fixed-scale quantities, held bill number nullability and unique per-device numbering, historical price snapshots, bill amendments and audit, customer credit/advance and returns treatment, multiple painter commission reversals, same-bill return item/refund references, idempotent operations and commit-safe change cursor. Do not assume current cloud tables are production complete. Keep only necessary fields and tables; do not reintroduce a financial account or debit/credit ledger. No existing data migration required for development.

## Ordered implementation
1. Isolate runtime identity: backend, SQLite, secure storage, installation ID, signed license, Android application ID, Windows app identity, admin session, local CLI config. Audit scripts and old project refs. Never apply copied migrations. Replace legacy migrations with the actual Lite migration history before enabling CLI deployments.
2. Finalize common schema contracts and transaction rules. Compare live cloud DDL to Drift; version-control matching migrations. Preserve UUID, shop isolation, actor/device, integer paisa, Pakistan business date, UTC timestamps, status, version and actual payment history.
3. Implement activation/setup and workers without accounts. Align admin and device licensing securely; signed license keys generated separately for Lite.
4. Implement billing, customer khata and commission transactions atomically with outbox and audit. Default full cash, Cash/Online only, partial/zero payment, registered customer for udhar, previous dues, held bill no financial effect. Explicit refunds/credit for overpayments and corrections.
5. Implement simple expenses and returns. Replace reporting queries, dashboard and history. Remove account routes, widgets, services, models, tests, stale SQL and dependencies only after all callers replaced.
6. Implement shop-scoped authorization and atomic sync commands; idempotency, conflicts, retry, pull and offline-only behavior. No broad client writes. Do not enable old bill sync.
7. Run Dart formatting, code generation, flutter analyze and automated tests; test Android and Windows with separate identity, print, activation, offline, reconnect, cross-shop isolation and duplicates. No release until validated.

## Acceptance
No active accounts, ledger, opening/closing, owner transactions, transfers, expense categories or edition flags. Cash/Online payments only. Reports distinguish sales, cash received, prior udhar recovery, expenses, commission and refunds; no invented actual cash balance/profit. Preserve real money and audit history. Old repo and database remain untouched.

## Status
Audit covers named repositories and paths, not every source file or runtime path. No business logic has been removed. No runtime tests performed. Keep the application disabled for normal use until the backend and local contracts are aligned.

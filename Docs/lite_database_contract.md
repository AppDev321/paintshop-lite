# Lite database contract — staged local foundation

This is a proposed executable SQLite schema in Docs/lite_schema.sql, not the active Drift schema. It preserves existing shop setup and product snapshot fields where needed, removes the accounting tables and uses integer paisa and milliunits. It has 28 tables including local outbox, cursor, conflicts and device state. Current app still uses legacy schema.drift and is not ready to run.

Design: one bill header with totals and immutable bill creator snapshot; line items directly linked to bill, cash/online receipts separate from prior customer recovery. Held bills have no confirmed financial effect and may have no number. No non-bill worker requirement. Return items and refunds use composite foreign keys to prevent cross-bill references. Credit offsets are distinct from cash refunds. No separate allocation or ledger tables. Reports derive from approved source records.

Pending: reconcile cloud columns and licensing history, owner-only worker management decision already retained in current implementation, product optional rates, subscription lifetime semantics, correction/return/commission invariants and overpayment/credit semantics. Confirm atomic business commands and audit payloads before switching active Drift include and regenerating code. Prioritize preserving actual payment history. The new SQL is a staged contract, not a migration; do not deploy to Supabase or run legacy migrations.

Validation: static table/reference check performed; actual SQLite execution and Drift compilation pending. Test confirmed/held bills, partial and old dues, corrections, refunds and cross-tenant/cross-bill rejection. No old repo or database changes.

# Cloud sync bootstrap contract

Deploy only after reviewing all sync drafts and running rollback validation.
The primary PC01 device submits stable existing local IDs, not balances or arbitrary rows.
The server takes owner details from the admin-created shop. It creates the owner, owner cash account, drawer and default shop settings atomically. Exact retry returns the original receipt; a different bootstrap after cloud initialization is rejected. No direct table privileges are added.

Client integration is intentionally not enabled yet. Before wiring this RPC:
- Persist a stable bootstrap operation ID across app restarts.
- Verify local owner and drawer IDs are the original setup records; do not infer from mutable names.
- Handle existing offline history, system accounts, settings and other workers through a separately validated import/replay path. Never label this bootstrap as a complete restore or historical upload.
- Additional devices must remain in restore-required state until complete snapshot and cursor reconciliation are implemented.
- Do not advance local pull cursor from the bootstrap receipt; it is a server watermark only.
- Test exact replay, changed payload, competing bootstrap, wrong device, revoked/suspended/offline-only device, cross-tenant IDs, expired subscription and rollback on ID collision.

Shop settings currently have shop_id as their sole key; the pull/snapshot contract must explicitly support that shape. The generic change publisher only supports entities with an id, so settings are not emitted here.

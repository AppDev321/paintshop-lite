# Paint Shop Lite — active instructions

This is the independent Lite repository: https://bitbucket.org/cuzzytech/paintshop-lite. The only authorized backend for this project is Supabase ref aatelgcsegidyoaexger. The original repository and original Supabase project are read-only references; never deploy or write to them.

The copied agents/AGENTS.md, Docs and legacy migrations describe the old product and are historical references, not controlling requirements. Do not apply the copied migrations or deploy old functions to the Lite backend. Do not run the app until its local identity, schema, activation and backend contracts have been reviewed and aligned.

Approved scope: Android/Windows offline-first Flutter POS and Flutter Web Super Admin; billing/printing, catalogue, customers and previous udhar, partial payments and recovery, painter commission and payments, simple expenses without categories, Cash/Online payments only, workers as transaction actors, returns/refunds, daily/monthly/custom reports, transaction history, device activation and subscriptions, necessary offline sync. No financial accounts, double-entry ledger, daily opening/closing, transfers, owner investments/withdrawals or Lite/Pro flags. Use integer paisa; preserve actual transaction history; enforce shop isolation and atomic operations. Keep Roman Urdu shopkeeper UI and English admin. Avoid speculative functionality and unnecessary layers.

Current checkpoint: initial cloud schema (28 tables) exists but client access, activation, sync and business invariants are pending. Audit dependencies before removing code. Keep changes small, test each phase and never claim unverified results. Do not commit secrets; only publishable client keys may be in app configuration.

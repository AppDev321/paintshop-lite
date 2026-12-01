# Paint Shop — Master Development Agent Handover v3.0
**Date:** 1 December 2026  
**Status:** Requirements and UI direction established; database architecture is the next milestone. No implementation, database migration, POC or production deployment has been verified.  
**Audience:** Local AI coding agent and junior Flutter developers working on the owner's Mac.

## 0. Read this first — mandatory precedence
This is the single consolidated project reference. Part I below is the latest controlling decision set. Part II reproduces the complete earlier master handover, including the UI specifications, 51-screen inventory, original business rules, 12 UX workflows and technical handover. Preserve the earlier requirements unless Part I explicitly changes them. In particular, do NOT follow older instructions requiring Figma, a separate clickable prototype, monthly-only licenses, mandatory online activation for every offline installation, encrypted backup/recovery keys, or an extensive automated test suite. Those decisions are superseded. Earlier instructions addressed to a design agent are historical, not the current execution plan.

Do not restart requirements discovery, introduce new products or paid services, or claim work is finished without actually completing it. Resolve only consequential unresolved accounting, authorization, synchronization or licensing rules with the owner before implementing them. A simple implementation is preferred to an elaborate architecture; correctness of financial records and separation of shops are non-negotiable.

# Part I — Current development decisions

## 1. Product, scope and project configuration
The product is a Roman Urdu digital bill book and khata for small Pakistani paint shops, initially 5–6 shops. It must be fast and easy for shopkeepers with low computer literacy. It supports the finalized eight business modules, without inventory/stock or distributor purchasing management. A single local-first app serves Android and Windows; a separate Flutter Web admin panel manages shops, licensing, devices and subscriptions. Do not add iOS, macOS distribution, or a separate backend service unless explicitly approved. Mac is the development machine, not a new product platform.

| Item | Current configuration |
|---|---|
| GitHub repository | https://github.com/AppDev321/PaintShop (private, owner-provided) |
| Supabase project URL | https://rguvynaobjqllkdpdgkj.supabase.co |
| Supabase project ref | rguvynaobjqllkdpdgkj |
| Android application ID | com.cuzzytech.paintshop |
| Flutter project name | paint_shop (recommended) |
| App display name | Owner suggested POS Paint Shop; Paint Khata is the recommended alternative, not yet explicitly confirmed. Keep configurable in one place. |
| Development machine | Apple Mac M4 Pro, ARM64, macOS 26.2 |
| Owner-reported Flutter | stable 3.50.0 |
| Owner-reported Dart | 3.14.0 |
| Owner-reported Supabase CLI | 3.4.0 |
| Owner-reported Android SDK | 37.0.0; platform android-37.1, build-tools 37.0.0 |
| Other reported tools | Android Studio, bundled JDK, Chrome, Xcode 26.0.1, CocoaPods |
| Production targets | Android and Windows shop app; Flutter Web super admin |
| Infrastructure goal | Zero initial hosting spend within free quotas; future costs not guaranteed |

The ChatGPT GitHub plugin is deliberately skipped. Repository access was not verified through that connector (404 before reconnect; tool subsequently unavailable; plugin installation requested 2FA). Do not require the owner to enable ChatGPT MFA, change account settings, make the repository public or share an access token. Use the local agent's authorized Git/terminal access instead. Do not assume local Git access or Supabase CLI authentication has already been completed.

## 2. Technology and simplified architecture
- Flutter/Dart, Material 3, Riverpod, feature-first architecture with practical data/domain/presentation boundaries; Drift/SQLite for the full local business database; Supabase PostgreSQL for online shops; Supabase Auth, RLS, SQL RPC for atomic financial operations, Edge Functions only for genuinely privileged functions such as device activation and license issuance; Realtime only as a notification hint for custom sync. Cloudflare Pages for admin web. GitHub Actions for Windows builds when needed. No separate Node/Nest/Python application backend, Firebase, paid sync service or payment gateway in initial scope.
- Local-first for BOTH modes: screen reads and financial writes use the local repository/database; online mode must not require a successful cloud round trip to complete a locally valid transaction. Never pretend local success means server confirmation.
- One logical business data model, two physical implementations (PostgreSQL and SQLite). Business entities and IDs align; DB-specific types, constraints and infrastructure differ. Use stable UUIDs generated locally, shop_id, appropriate foreign keys, exact money representation (integer paisa), timestamps and versions. UTC storage and clear Pakistan local display/business date. Do not use floating point for money. Resolve quantity/commission rounding policy before posting those operations.
- Cloud-only candidates: shops, entitlements/plans, subscription payments, registered devices, activation codes, admin memberships, operation receipts, ordered change log. Local-only candidates: durable outbox/sync metadata/conflict records/local preferences and backup metadata. A local shop identity and entitlement snapshot must exist even without cloud connectivity. Keep device credentials separate from portable business backups. Exact table names, fields, constraints, indexes, RLS and migrations remain to be designed; previous table lists were examples, not approved final schemas.
- Financial transactions (bill, items, payments, commission, ledger effects and online outbox where applicable) must commit atomically. Corrections/reversals preserve history. Idempotency receipts, version checks, ordered pulls, tombstones and explicit conflict handling prevent silent duplication/loss. Avoid last-write-wins on posted financial records. Never assume offline devices have identical current balances.
- Use simple repositories and use cases for business operations (e.g. complete bill, collect old debt, return goods, settle worker, restore backup). Straightforward CRUD need not have an interface/use-case wrapper for every action. Do not create a generic framework, excessive DTO layers, or needless abstraction.

Suggested structure, adapt only when useful:

```text
lib/
  app/
  core/
    database/
    network/
    sync/
    backup/
    theme/
    widgets/
    shortcuts/
    layout/
    utils/
  features/
    activation/
    home/
    billing/
    products/
    customers/
    painters/
    returns/
    expenses/
    workers/
    accounts/
    reports/
    subscription/
    settings/
  main.dart
```

A major feature may use `data/{models,datasources,repositories}`, `domain/{entities,repositories,usecases}` and `presentation/{providers,screens,widgets}`. Do not create empty folders or one-line forwarding layers for the sake of architecture. Keep admin web isolated from shopkeeper-specific privileged logic; decide actual repo/app workspace structure during architecture, not by duplicating all code.

## 3. Offline-only and online+offline modes — approved addition
One app and one core schema; connectivity entitlement is independent of commercial license. Both modes provide all core shop functions, local history, printing/export and backup. The distinction is access to cloud business synchronization and multiple-device convergence.

| Capability | Offline only | Online + offline |
|---|---|---|
| Local SQLite full history | Yes | Yes |
| Internet needed for routine billing | No | No |
| Automatic and manual local backups | Yes | Yes |
| Manual export/import | Yes | Yes |
| Cloud business-data upload/download | Disabled | Enabled when authorized and connected |
| Multiple independent devices | No automatic merge; initial pilot one primary device | Supported through sync |
| Future upgrade | Validated initial upload | Normal incremental sync |

Offline mode must not secretly upload business data or run pointless retry loops; a later explicit upgrade can create the initial synchronization state from the complete local dataset. License issuance/verification is distinct from business-data synchronization. An offline shop may be registered in admin metadata without sending its sales or ledgers. Admin cannot remotely see offline business records, backup status or activity unless the device intentionally connects and shares appropriate metadata. Do not support arbitrary multi-device offline imports as automatic merge.

### Offline-to-online migration
1. Owner/admin authorizes the online entitlement; establish the same shop identity and device authorization, never silently create a different tenant.
2. Create a consistent safety snapshot. Validate schema, shop identity, business invariants, record IDs, relationships and totals. Temporarily gate financial writes during the initial cutover or explicitly account for writes made during it; choose simple safe approach.
3. Upload dependency-ordered data through controlled, bounded, resumable, idempotent operations; preserve original IDs, bill numbers, timestamps, ledgers and correction history. Never re-post historical sales just to migrate them.
4. Verify cloud counts, monetary totals and key balances against local snapshot, and verify all migration batches acknowledged. A partial failure must not activate online mode or duplicate entries on retry. Handle nonempty cloud tenant/previous device data explicitly; never blindly merge or overwrite.
5. Enable ongoing push/pull sync only after successful reconciliation, with a verified cursor. New online devices activate and fetch authorized history. Keep rollback/recovery path and local safety snapshot until verification succeeds.

Pilot: one shop offline-only on a primary billing device and one shop online+offline (multiple devices if available). Compare day-to-day speed, ease of use, backup/restore, disconnected operation, synchronization, duplicate prevention and power/interruption recovery. The owner wants both modes implemented before pilot. Real-user feedback comes from the functional app, not a Figma prototype.

## 4. Licensing and administration — approved addition
Commercial entitlement and connectivity are separate axes. Monthly and lifetime licenses are explicitly requested; free/trial are proposed admin options and may be supported without adding elaborate billing automation. Lifetime means no routine subscription expiry for the purchased entitlement, not unlimited free future hosting by default. Confirm commercial policy for lifetime online cloud charges before sale. No price, grace length, trial duration or device limit is finalized.

| Plan | Meaning |
|---|---|
| Monthly | Per-shop time-limited entitlement; manual renewal |
| Lifetime | One-time payment; no routine expiry for purchased entitlement |
| Free (proposed) | Admin-granted entitlement |
| Trial (proposed) | Admin-granted limited duration |

Shopkeeper no traditional signup/login. Admin creates shop, selects mode and plan, issues activation authorization and manages device allowance, status and renewal. For online devices use one-time code and supported Supabase Auth; validate tenant/device access with RLS and server-side privileged operations. For offline-only installations support initial online activation or a signed offline license file as the proposed disconnected provisioning path; settle exact issuance/device binding before implementation. A signed license is not backup encryption: keep license signing private keys server-side/admin-controlled and client verification public key only. Never embed service-role key, admin secret or license signing secret in application.

Monthly offline renewal may require periodic connection or renewed signed license file; exact validity and renewal policy pending. Lifetime offline should work indefinitely without routine internet check, but offline revocation cannot be guaranteed. Offline clock tamper detection is best-effort; do not promise absolute enforcement. History and export remain available after expiry/restriction, with appropriate handling of previously valid unsynced operations. No deletion of data due to expired license. Admin verifies actual payment (Cash where supported by business policy, JazzCash, Easypaisa, bank); record method, reference, amount, verification and covered period. Renewal must not be applied twice. No automated gateway in v1. Admin revenue views separate recurring, lifetime and actual collected payments; offline shop status does not imply live activity.

## 5. Simple backups, export and import — approved addition
**No custom backup encryption, backup password or recovery key.** Owner explicitly rejected those features for simplicity. Use ordinary application/OS storage protections; explain unencrypted backup contains shop/customer/financial data and anyone holding the file can read it. Preserve cloud tenant isolation, device authentication and basic access controls. Do not include service keys, refresh tokens or other authentication secrets in portable export. Backup checksums are for corruption detection, not proof against malicious tampering.

- Automatic local backup target: every 30 minutes while app is active, for both software modes. Run on resume/start when a backup was missed, as appropriate. Android may restrict background execution, and a powered-off device cannot create backups. Do not guarantee a fixed background schedule. Display last successful backup, last failure, and next due when active. Use a consistent SQLite snapshot/backup mechanism compatible with WAL and active writes; do not blindly copy the live `.db` file. Run without blocking UI, serialize backup/restore jobs, validate integrity, write to temporary file and publish only after success. Keep previous valid backup if a new attempt fails.
- Proposed retention (adjust after size measurements): last 48 half-hour snapshots, last 30 daily snapshots, last 8 weekly snapshots; deduplicate unchanged content where practical, rotate only successful backups and never automatically remove manual/protected backups. Backup before schema migration and import/restore. Low storage warning and safe cleanup; no uncontrolled disk growth. Retention numbers are recommendations, not owner-fixed limits.
- Default app-managed backup directory plus user-selected external folder/USB/export destination (Android platform document picker/permissions, Windows folder picker). External copies matter because same-device backup cannot protect against disk failure, theft or factory reset. User-managed Drive copy may be optional; no required cloud backup service for offline users. Cloud sync is not an independent backup and does not preserve all unsynced data on lost device.
- Manual `Abhi Backup Banayein`, `Data Export Karein`, `Data Import Karein`, `Backup History`, `Backup Location`. Show simple Roman Urdu status/errors. Online mode also shows sync status; offline-only shows mode and online upgrade entry instead of constant sync warning. Proposed directory layout: Database/paintshop.db; Backups/{Automatic,Daily,Weekly,Manual}; Exports. Use OS-appropriate paths; never hardcode Mac user paths in app.
- Portable backup format proposed `.paintbackup` containing consistent database snapshot, format/schema version, shop identity, timestamp and integrity information; may also contain pending operations and reconciliation metadata needed for recovery, never transferable auth secrets. Exact format to be decided during database design. Support compatible Android/Windows restore, reinstall, corruption and replacement device. Use backwards-compatible migration path or clear unsupported-version error.
- Restore: choose file -> validate format, schema compatibility, Shop ID, integrity and relationships -> show backup date/summary and explicit replace confirmation -> safety backup of current data -> quiesce database access and safely restore/migrate -> verify integrity/balances -> reopen -> report success only after actual durable restore. Preserve existing data on failure. First-time replacement device needs an authorized shop identity/activation; no restore of another tenant by mistake. Restore history records outcome. No password/key workflow.
- Online backup restore is reconciliation, not unconditional overwrite of cloud: preserve pending local changes, validate operation receipts and cursors, refresh/reconcile current cloud data. Resolve divergent data explicitly. Offline restore may replace local database only after explicit confirmation; if importing older snapshot, explain entries after backup date may be lost. No automatic arbitrary merges between databases.

## 6. Coding standards — owner-mandated
**Junior-developer readability is the default.** Simpler correct code beats clever code. Architecture must remain understandable, not enterprise-heavy.

- Descriptive names, clear control flow, short focused functions, straightforward types, sound null safety, modern stable Dart/Flutter idioms. Avoid nested logic where early returns improve clarity. No magic values scattered across screens; meaningful constants/config. Avoid duplication of accounting rules and reusable UI patterns. Do not hide business logic in widget callbacks or database UI code.
- Use compatible, actively maintained stable packages; check actual versions and SDK constraints at setup. Lock resolved versions for reproducible builds. Do not blindly upgrade existing projects or add package for a trivial native feature. Prefer built-in APIs and the agreed stack. No experimental dependency or paid service without a demonstrated need and owner approval.
- Meaningful use cases for complex business actions, repositories for data access, feature-first folders. No unnecessary class/interface per method, generic base repository, excessive dependency injection layers, or elaborate architecture solely for appearance. Keep queries readable and parameterized; use appropriate indexes, select only needed columns, pagination/limited results, avoid N+1 queries and repeated recalculation. Financial operations transactional and exact. Maintain versioned migrations for both databases.
- UI isolate does rendering and lightweight work. Use async/await for network and file I/O; use Drift background database execution appropriate to the platform; measured CPU-heavy parsing/export/import/report/PDF work can use a worker isolate when beneficial. `async` alone does not move CPU-heavy synchronous work off UI. Do not spawn an isolate per trivial operation. Bound sync concurrency and batch sizes, avoid overlapping sync and backup jobs, debounce search, avoid needless polling and repeated API calls, lazy load long lists, selective Riverpod watches. Release controllers, timers, subscriptions and native resources; provider lifecycle must be deliberate. Avoid holding complete large lists in memory unnecessarily. App should remain smooth on modest Android phones and Windows laptops.
- Error handling: preserve entered data, rollback failed financial operations, actionable Roman Urdu errors, no silent failures, bounded retries/backoff, no sensitive-data logging, no excessive debug logging. Clearly distinguish pending vs confirmed payment, local vs synced commit and successful vs failed backup.
- Minimal documentation and comments: no auto-generated lengthy docs, redundant explanations, per-feature README spam, or comments narrating obvious code. Short comment only for non-obvious accounting, sync, security or migration invariants. Use one concise root `AGENTS.md` in actual repo with these controlling rules, and a reference to this master handover; do not create lots of secondary documentation. Do not claim an installed agent skill has been modified.
- Owner says automated tests are not required initially. Do not spend time building a comprehensive unit/widget/integration test suite or test framework. Still run formatting/analyzer and actual builds, and manually verify critical flows on real/runtime platforms before pilot (money totals, commission, transaction rollback, restore, device isolation, sync retry/conflict, licensing). This manual verification is the minimal safety recommendation; it is not a requirement for extensive automated test coverage. Never claim a check passed without evidence. If an issue cannot be verified on Mac, state the blocker.

## 7. UI/UX coding standards — owner-mandated
Build actual Flutter UI directly; no mandatory Figma or separate clickable prototype. The prior approved direction and detailed screen specs in Part II remain authoritative. Modern, polished and attractive without compromising simple use. Real functional app will be reviewed with shopkeepers. Use Roman Urdu, clear icons plus text for important actions, clean typography, balanced whitespace, Material 3, responsive layout. Never use unnecessary visual complexity. Use system/accessibility focus, scalable text, meaningful labels, no tiny mobile hit areas. Retain bottom sheets/dialog rules from earlier design.

Central theme: one place to change font family, color scheme, typography, spacing, radius, control styles, elevation and state colors. Reference teal #00695C, light teal #DCEFE9, background #F5F8F7, white surfaces, warning amber, error red. Use theme tokens instead of hardcoding colors/font per screen. Font family configurable; Roboto/system sans is proposed. Maintain contrast and numerical alignment; change one theme configuration to affect entire app. Shared controls/components for repeated patterns, not every native widget wrapped needlessly.

```text
core/
  theme/{app_theme.dart,app_colors.dart,app_typography.dart,app_spacing.dart}
  widgets/{app_button.dart,app_text_field.dart,app_search_field.dart,
           app_bottom_sheet.dart,app_dialog.dart,app_snackbar.dart,
           app_table.dart,app_empty_state.dart}
  shortcuts/app_shortcuts.dart
  layout/adaptive_layout.dart
```

Suggested names, not mandatory file-per-component. Reuse payment entry, customer/painter ledger, form fields, search, filters, receipt and status patterns. Mobile bottom sheets must be keyboard/scroll safe; Windows compact dialogs and adaptive workspaces, not mobile stretched wide. Proper Material icons, tooltips and accessible labels. Use shared error/loading/empty/pending/conflict states.

Centralized desktop shortcuts with Flutter Shortcuts/Actions/Focus as appropriate. Proposed mapping: Ctrl+K global search; F2 Naya Bill; F3 Hold Bills; F4 Purane Bills; F5 Maal Wapsi; F6 Mazeed Maal; F7 Customer Wasooli; F8 Painter Payment; Ctrl+S save; Ctrl+P print; Esc dismiss/back. Show keyboard hints. Handle focus in inputs/dialogs, modal scope, disabled actions, key repeat, OS/browser collisions, and avoid duplicate submission or destructive shortcut actions. Support Tab/Shift+Tab, Enter when appropriate, arrow navigation in lists. Mobile hardware keyboard support where useful. Validate exact shortcut mapping on Windows; no Mac-only assumptions.

## 8. Local setup and repository workflow
Do not touch unrelated repositories (the earlier terminal output came from a different Android project). Work in a dedicated clone/worktree of PaintShop. First inspect existing repository status and files; do not overwrite work, reset branches, force push, or publish secrets. Use clear small commits and normal Git push only when authorized. If no access, ask the owner to configure local GitHub authentication, not ChatGPT connector. The supplied repo is private and must remain private. Example commands below are for the local coding agent, not claims that they have run.

```bash
# Choose a dedicated workspace first, then clone only if it is not already cloned.
git clone https://github.com/AppDev321/PaintShop.git
cd PaintShop
git status
flutter doctor -v
supabase --version
```

Reported `flutter doctor -v`: Flutter, Xcode, Chrome and network available; Android toolchain warning due to two adb binaries and some unaccepted licenses; one connected Android device unauthorized. Git, editor, Node/Docker availability not independently verified. If needed, accept Android licenses with `flutter doctor --android-licenses` (owner reviews agreements), inspect `which -a adb`, prefer SDK platform-tools, authorize USB debugging on phone; don't uninstall other toolchain dependencies blindly. Verify `flutter devices` and run on Android. Node.js/Docker optional unless actually needed by tooling. Supabase CLI installed as reported; authentication status unknown. `supabase login` interactively; link project ONLY after verifying project identity and planned local migrations. Never run `supabase db push`, reset remote data, or execute destructive SQL before reviewing architecture and obtaining authorization. Keep database password, privileged keys, personal tokens out of chat, logs, backups and repo; use secure local env or CI secrets. Client publishable key and project URL may be configured when needed; publishable key not provided yet. No service-role secret in app. Use `.gitignore` and safe environment configuration.

Mac cannot natively build Flutter Windows executable. Write platform-neutral code and use GitHub Actions Windows runner (within free quotas) or a Windows machine for build. Manually run Windows app on actual Windows environment, including keyboard shortcuts, file pickers, printing and backup paths. Android + web can be developed on Mac. Do not add macOS target just because Mac is available. Check hosting quota/current package compatibility before actual deployment; no promise of unlimited free hosting.

## 9. Current execution order and deliverables
Owner explicitly chose to skip separate Figma/prototype and move to development. The next task is database architecture; do not immediately generate the whole application. Use the complete business/UI baseline in Part II and current overrides in Part I.

1. Inspect repository, Flutter environment and access status. Establish a concise root agent instruction file when starting repo work. No unnecessary supporting docs.
2. Design master logical database schema: entities, exact field types, keys, tenant-safe relationships, indexes, transaction boundaries and accounting invariants; map PostgreSQL vs Drift/SQLite; include offline-only mode, licensing, backups, sync/upgrade and audit. Identify the minimum real blockers. No unapproved schema decisions hidden in implementation.
3. Define simplified technical architecture and a small feasibility POC/manual verification for device auth/RLS, transactional local save, duplicate-safe sync, offline upgrade and restore. No large test suite. Do not deploy production migrations until reviewed.
4. Establish Flutter app foundation, centralized theme and components, navigation/adaptive layouts and keyboard shortcut handling. Initialize the approved stack and migrations. Confirm app display name before distribution.
5. Implement core products/rates, customers/painters/workers/account masters, daily opening, billing/hold/payment, receipts, khata, commission, returns/exchange/add goods/corrections, expenses/worker settlement, daily reports, backup/restore and offline/online activation/sync. Use dependency-aware incremental tasks; build shared financial operations before screens that rely on them. Finish admin shops/devices/plan/renewal and migration workflow. Both pilot modes must be functional before shop rollout. The earlier sprint list is a proposed sequence, not time estimates.
6. Run formatting/analyzer/build and manual critical-flow checks. Pilot one offline-only and one online shop, observe real usability and resolve issues. No separate Figma or pre-development prototype gate. Deployment only after genuine manual verification and owner approval.

Task completion report should be compact: changed files, implemented behavior, commands actually run, relevant manual checks/results, unresolved blocker, next task. No long reports or unnecessary documentation. Maintain clear branch/commit boundaries and do not silently alter business rules.

## 10. Open decisions (do not invent answers)
- App display name (Paint Khata suggested), exact subscription/lifetime online commercial policy, price, trial/free policy, grace/reminders, renewal calendar, device limits, offline monthly validity, offline license provisioning/revocation and entitlement upgrade policy.
- Return amount maximum and unknown pack conversion; exact quantity and commission rounding; allocation/spillover, return credit/advance adjustment, old due handling and concurrent offline operations; receipt numbering; daily closing across offline devices; owner authorization/worker attribution. See earlier detailed open issues in Part II; do not override.
- Backup retention numbers and actual snapshot format/storage size policy; safe replacement-device import and nonempty-cloud migration reconciliation. No custom encryption or key system; this decision is final.
- Printer models/receipt format, exact keyboard mapping, actual free-tier capacity, device performance, schema/migration details and supported Supabase Auth implementation. These need validation, not more design-discovery questions.
- Repository local access, Supabase login, Android licenses/ADB/device authorization and client publishable key setup remain unverified/pending. GitHub plugin is not required. No credentials requested in chat.

# Part II — Complete prior requirements and UI/UX reference
The material below is retained from the existing v2.0 master handover for full business and design detail. It is a historical baseline, not a second competing execution plan. **Part I takes precedence over every contradictory statement below**, including older deliverables, progress labels, licensing and backups, activation, documentation/test instructions and Figma. The design reference for the remaining screens is delegated guidance, not a claim actual screens exist.

---
# Paint Shop — Complete UI/UX & Implementation Agent Handover v2.0
30 November 2026 | Consolidated design brief and requirements baseline | Not implemented

## 1. Start here — instructions for the receiving agent
You are responsible for completing a practical digital bill book and khata product for Pakistani paint shops. Read this entire file before working. It includes the latest design decisions, complete screen inventory, original business requirements, and selected technical architecture. Do not ask the owner to repeat settled requirements. Design remaining screens using these patterns; do not generate unnecessary chat previews. The owner has accepted the overall design direction and delegated completion of the remaining design concepts. This is not approval of unbuilt Figma frames, tested software, or unresolved accounting policies.

Precedence: the latest decisions in Sections 1–10 override conflicting earlier statements in the appended documents. The technical addendum overrides the original shared mobile/password login and older hosting assumptions. The original business handover remains authoritative for business rules not explicitly changed. The inventory is a baseline, not a limit on required screens. Where requirements conflict or are unresolved, document the issue and obtain approval before implementing consequential financial or security behavior. Do not invent new features.

Deliverables in order: reconcile all requirements to screen IDs; create a Material 3 design system and responsive Figma frames; create a clickable prototype with meaningful states; run shopkeeper usability tests and revise; prepare technical architecture, database design and POC; then implement and test. Do not claim any of these are complete merely because this document exists.

## 2. Product and visual system
- Target 5–6 shops initially, multiple Android phones and Windows laptops per shop; separate Flutter Web super admin. Zero initial recurring infrastructure budget within provider limits. Offline-first, shop-specific data, monthly per-shop subscription.
- Shopkeeper-facing language: simple Roman Urdu, familiar terms such as Bill, Cash, Hold, Payment, Sync permitted. No language selector in baseline. Use PKR, clear dates and clear financial directions (lene hain / dene hain), not ambiguous signs alone.
- Minimal Material 3; reference primary teal #00695C, selected/container #DCEFE9, background #F5F8F7, white surface #FFFFFF, dark text #17352C, secondary #60766D, outline #DCE6E2, warning #94651D on #FFF3DF, error #B3261E. Exact shades can be refined for contrast; avoid decorative gradients, excessive cards, shadows, icons, charts and animation. No product photos. Use color with text/icon, never color alone.
- Proposed typography: Roboto/system sans, 14–16 logical px body, 12–13 secondary where legible, 20–24 headings and key totals, tabular financial numbers. Spacing scale 4/8/12/16/24, radius 8–12, normal control heights; Android touch target at least 48dp even if visual button smaller, Windows controls approximately 36–40 logical px. Check contrast, keyboard focus, text scaling and long Roman Urdu labels.
- Android: compact single-column content, adaptive tables as rows, bottom navigation Home/Bills/Khata/More (exact tabs refine in prototype), important actions visible, sticky footer for billing; Windows: 220–240px collapsible sidebar, top search, compact tables, split workspace, bottom status bar; target 1280×720 and 1366×768, resize and DPI test. No stretched mobile layout; preserve functional parity. Avoid duplicate navigation unless justified.
- Common header: shop name, selected worker and change-worker entry, status and settings. Worker selection is not separate authentication. Proposed shortcuts Ctrl+K search, F2 new bill, F3 holds, F4 old bills, F5 return, F6 additional goods, F7 customer collection, F8 painter payment, Ctrl+S save, Ctrl+P print, Esc close; check OS/browser conflicts, show hints, never trigger destructive actions accidentally.

## 3. Universal interaction contract
Mobile: use Material modal bottom sheets for pickers, quick forms, filters, discount, options, quick payment, sync and subscription details; scrollable, safe-area and keyboard-aware, clear title/close, accessible focus, sticky primary action. Laptop: centered searchable dialogs for quick forms/pickers, dropdowns/context menus for options and filters, anchored popovers for short details. Do not use sheets for long multi-step billing/return workflows; use full routes. Use alert dialogs for destructive actions, financial reversals, uncommitted changes and explicit financial decisions. No nested modal stacks: replace or step within the current modal. Ordinary saves use snackbar and updated screen; receipts/confirmation screens where the established workflow requires them. No success before durable local save; distinguish local and cloud success. Disable duplicate submission while processing. Inline field errors, preserve input on failure, keyboard traversal, focus restoration, accessible labels, cancellation path. Design empty, loading, offline, stale, pending, error, conflict, permission, expired license and recovery states on every relevant screen. Never show fictitious balances or a false synced status.

## 4. Core design references (approved direction)
### 4.1 Home V5 — SHOP-003
Desktop: sidebar with modules and compact subscription status; main header Home/date and primary Naya Bill; global search immediately underneath or in persistent top header; four clickable counters; six quick actions; daily summary; compact Hold Bills table with Continue; subscription warning only when needed; footer online/pending/last sync. Mobile: search at top, 2x2 counters, 2-column quick actions, compact daily summary and hold list, bottom navigation. Preserve all operational actions.
- Global search: customer name/mobile, bill number, painter name, product name/brand/size. Partial matches, grouped results and filters Sab/Customer/Bill/Painter/Product. Search local authorized shop data including unsynced records; offline may be incomplete. Customer result -> Khata, Purane Bills, Wasooli, Naya Bill. Bill -> Details, Maal Wapsi, Mazeed Maal, Print/Share. Painter/product -> relevant detail. Keyboard shortcut Ctrl+K proposed.
- Counters: Aaj ke Bills, Hold Bills (all outstanding dates), Complete Bills (today), Maal Wapsi (today's return events). Define Aaj ke Bills as a date-scoped count distinct from cross-date holds; do not assume counts always add up. Completed credit bill is not held. Counters open appropriate filtered lists.
- Quick actions: Maal Wapsi, Mazeed Maal, Customer Wasooli, Painter Payment, Naya Kharcha, Worker Payment. Naya Bill primary. Return can search old bill or manual return without bill. Daily summary separates sales, current bill collection, outstanding, old collection, expense and return; use precise ledger definitions, not invented calculations.
- Hold preview shows customer, amount, date/time, Continue. Resuming preserves draft ID; discard with confirmation. Pending conflicts visible.

### 4.2 Naya Bill — SHOP-004/006/007/008 — approved three-step flow
Step 1 Maal: customer name/mobile at top, search existing by either; cash customer optional, credit/advance requires name and mobile; show old udhaar, advance and historical rates separately, never auto-add old debt to new sale. New customer saved when bill completed. Product search, frequently sold products, custom item with optional catalogue save, editable qty default 1, unit, rate, line total, remove. Show prior customer rate/date as reference; old/current/custom choice. Discount and painter sections compact/expandable; support multiple painters and approved commission rules. Desktop editable line table left and summary right, mobile item rows and fixed footer. Hold and Payment actions; hold has no sale/payment/commission posting. Daily opening prerequisite. Preserve draft on navigation and confirm discard.
Step 2 Payment: always required for finalizing. Cash and full new bill amount default; old khata collection blank and optional; separately display new bill paid, old collection, advances/adjustments, actual total money, and resulting balance. Support partial, full, udhaar, split methods/accounts, online receipt confirmation/pending, advance with consent and approved credit rules. No automatic offset. Back to Maal preserves inputs; final save atomically posts ledger and outbox. No duplicate collections.
Step 3 Bill Complete: itemized receipt with shop, bill number, actual date, customer, items/units/qty/rate/line totals, discount, net bill, current payment, old collection separately, remaining balance; Print, WhatsApp, Download, Agla Bill, Home. Printing optional; printer failure does not undo sale. Also direct Mazeed Maal, Maal Wapsi, Correction. Additional goods after payment (even after printing) preserve same bill ID/number, append dated sale/commission and only additional payment or credit; reprint updated bill. Never charge old payment again. Customer copy excludes painter commission/internal details.

### 4.3 Bill Details & Maal Wapsi — SHOP-009–014 — approved
Bill detail: customer name/mobile, date, complete vs payment status, items, total/discount, paid and due; internal linked painter section (each painter, commission total/paid/remaining, open painter khata); action buttons return, add goods, history, correction, print/share, customer khata. All payment/return/addition history linked and audited. Distinguish correction of a mistake from actual physical return.
Return step 1: checkboxes for multiple original items/purchase entries, available remaining quantity, original rate/discount reference, Poori Packing/Adhoori Packing for selected items, appropriate units and quantity. Return value per selected line blank and manually entered; do not automatically fill by rate. Optional reason normal return; manual return without bill requires reason. Prevent duplicate full/partial quantity; 22kg example supports meaningful weight conversion. Unknown capacity/discrete fractional validation and return-value ceiling unresolved; do not silently decide.
Return step 2: show return credit, existing due, explicit choice refund/adjust/mixed/pending; choose same/other bill allocation with consent; actual money only when received/paid, account and method. Suggest commission deduction per painter, editable and confirmed; if already paid, recovery or future offset, not fake cash. Exchange option Mazeed Maal uses billing pattern; separate return and sale, settle difference. Preserve same bill number, updated bill and separate receipt, history and corrections. No time limit. Manual return accessible from Home; no unverified automatic commission deduction. No automatic netting or stock impact.

### 4.4 Customer and Painter Khata — SHOP-015–022 — approved
List: all customers default, name/mobile search, filters Sab/Udhaar/Advance/Refund/Clear, gross total receivable and payable separately, row shows balances and opens individual. Include inactive with outstanding as applicable. Individual: identity, separate udhaar/advance/pending refund, always-visible Paise Receive, Advance Lein, Paise Wapis Dein, Naya Bill (preselected), Khata Bhejein. More sheet/menu: adjust, edit, waiver with reason, merge after verification, inactive. History all/bills/payments and relevant filters, date, transaction amount/direction, running balances, tap opens source bill/payment and correction. Share/print full or selected-date statement. Painter reuse: total payable/receivable, commissions linked to source bills, Paise Dein, Advance Dein, Paise Receive always visible; correct commission and payment history, no painter commission on customer receipt. No automatic netting.

### 4.5 Reusable Payment Entry — SHOP-018/022/027 etc. — accepted direction, finish variants
Mobile bottom sheet / desktop centered dialog; title and identity, current gross obligation, amount blank, shortcuts 1000/2000/5000/Poora Khata, cash default, bank/JazzCash/Easypaisa, actual account holder/source/destination. One eligible account auto-select; multiple require explicit selection (do not silently default to owner). Online payment confirmation or pending; pending does not reduce confirmed balance or create actual cash. Optional specific bill allocation, oldest-first suggested and editable; show allocation amounts and validate sum. Split payment editor with method/account/amount per line and confirmation as applicable. Note/reference/date optional per business rules. Extra collection/payment above due requires explicit advance confirmation where allowed; worker excess verify, not silently convert. Refund must select source advance vs return credit, respect available obligation. Advance separate without auto-offset. Show before/after balance, actual cash and pending separately, receipt print/share for applicable flows. Worker settlement returns to updated worker ledger per original spec. Correction from history. Protect unsaved data and duplicate submit. Actual allocation, split, refund, receipt generation and persistence were not implemented in chat demo; agent must design those states.

## 5. Remaining core screens — delegated design specifications
### 5.1 Maal Aur Rate (SHOP-032–034)
Top search by name/brand/size/category, Naya Maal primary, active/inactive filter. Desktop compact table columns name, variant, unit, rate, status, actions; mobile rows with readable name/unit/rate and edit. No stock count, supplier, product image or profit. Add/edit form: required name/unit, optional default sale rate (blank permitted), brand/category/size/colour/quality/packing; custom unit and decimals where meaningful, nonnegative rate. Explicit optional fields under Mazeed Options. Rate changes affect future defaults only; preserve historical rates. Inactivate/reactivate; no hard deletion of referenced product. Offline catalogue and local pending edits; show conflicting updates. Product picker shares search/list but selects an item rather than editing catalogue. Include empty, missing rate, duplicate variant and validation states.
### 5.2 Aaj Ka Hisaab (SHOP-028–031 plus expense/worker views)
Date filter Aaj/Kal/Hafta/Mahina/Saal/custom. Summary: sales separate from actual money; incoming/outgoing by category and account, customer recoveries/advances/refunds, painter payable/payments/recovery, expense accrued/paid/pending, contributions/withdrawals, Doosri Payment, transfers, worker settlements and corrections. No graphs, profit, inventory or payroll. Account table: opening, actual in/out, expected, manually counted closing, difference; mobile expandable account cards. Opening compulsory before billing per active owner account/day, zero allowed, previous closing reference only; worker-held balance carries separately. Closing optional, actual values manual, difference never auto-adjusted. Backdated changes update historical reports without silently changing next opening. Show offline incomplete warning and last sync; other devices may contain unknown unsynced records. Actions: opening/closing, worker hisaab, personal paise dale/nikale, doosri payment, account transfer, expense. Separate actual vs expected; transfers not income/expense, fees separate. Combined summary print/WhatsApp; standalone expense report in system only. Painter performance per original rules, not worker performance; linked multi-painter sale counted once overall.
Expense list defaults today, date filters and totals accrued/paid; add expense name and positive blank amount, frequent names, cash/full paid default, category/note/recipient optional, partial/pending in options, later payment linked to original. Save returns list. Worker list/ledger: all workers, owed to/from distinct, receipt/payment, transfer actual holder/account, personal wallet business money only; reimbursements not duplicate expense. Use payment template and original rules.
### 5.3 Super Admin Dashboard (ADMIN-001–010)
Separate authenticated Flutter Web admin, desktop-responsive Teal Material 3. Header/admin identity, sidebar Dashboard/Shops/Subscriptions/Payments/Devices/Settings. Overview compact counters total shops, active/trial, expiring, expired/suspended, expected monthly recurring revenue separate from verified collections and pending renewals. Search shops; expiry/status filters; renewals table with shop, expiry, amount, status, action. Register/edit shop with identity/contact, plan price/trial, status. Shop details tabs subscription, payment history, devices and audit. Generate per-device expiring single-use activation code, copy/show expiry, revoke with confirmation, show last seen if verified. Manual payment verification form amount, method, reference, coverage period, actual receipt date, verification actor, audit; renew idempotently, suspend/reactivate explicit confirm; no automatic gateway v1. Admin actions require online server authorization. Never expose secrets or other shops' data to shopkeeper. Price, trial, grace, device limits configurable after policy approval; example Rs.1500 not final. Design empty/error/unauthorized/duplicate payment states.

## 6. Activation, subscription, sync and backup UI
Activation: first installation online, one-time code, verify and provision securely; invalid/expired/used code, retry/contact admin, initial download progress, authorized identity, optional local PIN. No traditional login/signup/daily sign-in for shopkeeper; admin authenticates separately. Existing authorized offline access within license validity.
Subscription: compact sidebar/settings status, mobile settings; near expiry small Home banner, expired/restricted prominent, details sheet/dialog plan/expiry/device count/payment instructions, refresh license online. Per shop all authorized devices, manual bank/JazzCash/Easypaisa payment verified by admin. Proposed warning 5 days, grace 3 days, price 1500 illustrative. After restriction preserve historical read/export and legitimate prior unsynced operations; no indefinite offline bypass. Signed license, trusted time and offline limits technical POC; no promise of instant offline revocation. Do not hide ongoing sync problems behind subscription state.
Sync: top status and desktop footer; distinct Online/Offline, Syncing, Pending count, Synced, Failed, Conflict. Details sheet/dialog last successful sync, queued count by type, failures/conflicts, manual Sync Now/retry, explanation local data safe only after durable commit. Automatic on app open/resume, connectivity recovery, new entry and remote notification, when runtime allows. Realtime is hint; durable push/pull and acknowledgements. Offline searches/reports may omit other devices; no false complete status. Conflict screen compare records/versions/actor/time and preserve input; no silent overwrite. Backup/recovery: last verified backup, secure export/restore, pending records protection, clear consequences and authorization. No actual backup guarantee until tested.

## 7. Reusable components and state matrix
Build tokens and components once: app shell, navigation, status indicator, search bar/result row, filter chips, responsive table/list row, summary/counter, amount input, quick amount chips, account/method picker, entity picker, product line editor, step header, ledger entry, receipt preview, bottom sheet/dialog, alert, snackbar, empty/error/loading state, conflict compare, subscription banner. Provide default/hover/focus/pressed/disabled/loading/error variants where relevant. Every route must have ID, entry points, back/cancel behavior, primary action, fields, validation, offline/entitlement behavior and linked source transaction. Design screens with realistic but fictional data. Use the same terminology across modules.

## 8. Agent execution and acceptance gates
1. Build traceability matrix from original business IDs and 12 workflows to inventory IDs and Figma frames. Add missing routes/interactions as needed (e.g. worker/account selection, manual return, exchange, payment splits, adjustments and audit). Do not treat 51 as a fixed limit.
2. Create Figma pages: Foundations, Components, Android, Windows, Admin Web, Interaction States, Prototype, QA. Use auto layout, variables/styles, component variants, responsive constraints, editable layers and stable frame IDs. Design core patterns first, then remaining inventory. No need to request individual chat approval for repeated patterns.
3. Prototype: activate -> opening -> home -> search -> new bill -> hold/resume -> payment -> receipt -> add goods -> return/refund/exchange -> customer/painter ledger -> payment -> daily reconciliation; offline pending/reconnect/conflict; subscription renewal/restriction; admin register/activate/renew/revoke. Include back/cancel and errors, not only happy paths.
4. Test actual shopkeepers on Android and Windows, including low computer literacy: find customer/bill, create cash and credit sale, collect old debt, hold/resume, partial packing return, commission check, payment and daily closing. Observe completion, errors, clicks, clarity; revise before coding. Test small screen, text scale, keyboard, no printer, poor internet and no connection.
5. Technical design/POC: prove device authentication/RLS tenant isolation, atomic financial transactions, idempotent sync, offline conflict recovery, signed license, backup/restore, printer compatibility, free-tier capacity. Implement only after design/test gates. Maintain source-controlled migrations, tests, audit and issue log. No standalone backend or stock module.

## 9. Decision register and review status
Owner accepted the overall UI direction and delegated remaining design. Home V5, Naya Bill three steps, Bill Details/Return, Customer Khata explicitly approved; Payment Entry direction accepted in latest overall approval; Products, Aaj Ka Hisaab and Admin specifications above are agent-authored completion instructions, not separately reviewed visual frames. No actual Figma, prototype, Flutter implementation, deployment or POC produced by this handover. Proposed exact colors/sizing/shortcuts may be refined without changing usability. Resolve before consequential implementation: return ceiling and unknown packing conversion, device/owner authority and shared worker attribution, signed license offline duration/clock tamper and late sync, subscription price/trial/grace/renewal calendar/device limits, backup retention/restore authorization, actual account and allocation conflict rules. Verify provider quotas and terms before production. Original business exclusions remain (no inventory, supplier purchasing, payroll, profit, tax engine, portal, automated messaging, payment gateway in v1).

## 10. Source appendices and precedence
The following three source documents are embedded to make this handover self-contained. They are preserved for traceability, not separately updated. Ignore their older progress labels and superseded login, button-size, color, language-option or technical assumptions according to Section 1. In particular: Roman Urdu only, normal adaptive controls, Teal reference, no traditional shopkeeper login, monthly subscription, and current design approval status above prevail. Original business rules remain authoritative unless explicitly superseded. Use appendices for full edge cases and workflow requirements.


---

# Appendix A — Master Screen Inventory (original v1.0)

# Paint Shop — Master Screen Inventory v1.0
**Status:** Planning baseline; Home V5 approved. All other layouts pending.  
**Platforms:** Flutter Android + Windows; Flutter Web super admin.  
**Purpose:** Give a design agent a compact, traceable inventory without generating a preview for every screen.

## 1. Design contract
- Minimal Material 3, teal primary (reference #00695C), neutral surfaces, readable contrast, ordinary-sized controls. Exact palette can evolve. No decorative charts or oversized buttons. Icons support text, never replace essential labels.
- Android: adaptive vertical layout, touch targets at least 48dp, bottom navigation plus More. Windows: sidebar, compact tables, keyboard navigation, responsive workspace; test 1280x720 and 1366x768. Avoid duplicate actions unless justified by workflow.
- Use simple Roman Urdu labels as working copy; final language options remain open. PKR amounts and clear dates. No traditional shopkeeper login or signup; one-time activation online, then offline access within license policy.
- Global search at top of Home and proposed persistent desktop header: customer name, phone, bill number, painter, product. Search locally including unsynced records; show grouped results with contextual actions. Never imply offline results are current across devices. Ctrl+K proposed.
- Every financial mutation must show validation, confirmation where consequential, success/failure, and correction pathway. A completed credit bill is not a hold bill. Do not silently overwrite financial records.

## 2. Shopkeeper screens (41)
IDs are stable planning identifiers, not implementation routes. Each row specifies purpose and primary actions. All screens except activation must support applicable offline and license states. A screen may become a responsive panel rather than a separate route after review.

| ID | Screen | Purpose / primary actions | Pattern |
|---|---|---|---|
| SHOP-001 | Device activation | Enter one-time code; validate online; retry invalid/expired code | Activation |
| SHOP-002 | Activation result / recovery | Show shop/device identity; continue; contact admin if revoked or activation fails | Status |
| SHOP-003 | Home | Global search; new bill; bill counters; shortcuts; daily summary; hold preview; sync and subscription | Dashboard |
| SHOP-004 | Naya Bill | Search/select items, quantities, rates, customer/painter, totals; hold or proceed | Billing |
| SHOP-005 | Hold Bills | All outstanding drafts across dates; search, resume, discard with confirmation | List |
| SHOP-006 | Held Bill Editor | Resume existing draft using shared billing editor; preserve ID and check conflicts | Billing |
| SHOP-007 | Bill Payment | Enter payment, balance, method; confirm completion or credit as applicable | Payment |
| SHOP-008 | Bill Complete | Show final bill and payment status; print/share; new bill or Home | Receipt |
| SHOP-009 | Purane Bills | Search by number/customer/phone/date; filter status; open bill | List |
| SHOP-010 | Bill Details | Items, totals, payments, history; print/share, return, add goods, correction | Detail |
| SHOP-011 | Bill Correction History | Show original and correction events; initiate permitted correction with reason | Ledger |
| SHOP-012 | Maal Wapsi | Find bill; choose eligible items and quantities; preview refund/ledger impact; confirm | Billing |
| SHOP-013 | Mazeed Maal | Find bill; add items; preview revised balance and confirm | Billing |
| SHOP-014 | Return / Addition History | Browse linked amendments and open source bill | List |
| SHOP-015 | Customers | Search/filter customers; create or open profile | List |
| SHOP-016 | Customer Khata | Balance, bill/payment history; receive payment, new bill, adjustments | Ledger |
| SHOP-017 | Customer Profile | Add/edit identity and phone; handle duplicates and approved merge workflow | Form |
| SHOP-018 | Customer Wasooli | Amount blank; quick amounts; cash default; optional bill allocation; advance confirmation; receipt | Payment |
| SHOP-019 | Painters | Search/select painter; create profile | List |
| SHOP-020 | Painter Khata | Commission due, payments, history; open linked bill or pay | Ledger |
| SHOP-021 | Painter Profile / Commission | Add/edit painter; configure commission only as allowed by finalized business rules | Form |
| SHOP-022 | Painter Payment | Blank amount; quick 1000/2000/5000/full; cash default; optional allocation; advance confirmation; receipt | Payment |
| SHOP-023 | Kharcha History | Search/filter expenses; open detail; correction | List |
| SHOP-024 | Naya Kharcha | Enter amount, category/date/note as required; save; correct via history | Form |
| SHOP-025 | Workers | Search workers; add/edit profile | List |
| SHOP-026 | Worker Hisaab | Show worker balance and entries; open payment/settlement | Ledger |
| SHOP-027 | Worker Settlement | Record payment or settlement under existing rules; confirm and show receipt | Payment |
| SHOP-028 | Roz ka Hisaab | Daily sales, collections, expenses, returns and cash reconciliation; date selection | Report |
| SHOP-029 | Opening Hisaab | Enter or review opening cash; confirm | Form |
| SHOP-030 | Closing Hisaab | Reconcile expected/actual cash, differences, notes; confirm closing | Report |
| SHOP-031 | Historical Reports | Date range and daily history; print/export; indicate incomplete sync | Report |
| SHOP-032 | Products | Search/filter catalogue; select/add/edit product | List |
| SHOP-033 | Add / Edit Product | Name, unit/variant, price and other approved fields; validate and save | Form |
| SHOP-034 | Product Details | View price and product information; edit or deactivate where permitted | Detail |
| SHOP-035 | Settings | Shop preferences, printing, subscription, sync, backup and optional local PIN | Settings |
| SHOP-036 | Shop Preferences | Shop identity, receipt settings and language if approved | Form |
| SHOP-037 | Printer / Receipt Settings | Select printer, format, test print; preview fallback PDF | Settings |
| SHOP-038 | Subscription Details | Plan, verified expiry, status, devices, renewal instructions | Status |
| SHOP-039 | Renewal / Restricted Access | Manual payment instructions, refresh license, contact admin; historical read/export remains available | Status |
| SHOP-040 | Sync Details | Connection, pending count by type, last success, failures/conflicts, retry and Sync Now | Status |
| SHOP-041 | Backup / Recovery | Show backup status; authorized export and safe recovery flow; never overwrite pending entries silently | Settings |

## 3. Super admin screens (10)
Separate Flutter Web app with authenticated administrator access; no admin secrets embedded in clients. Administrative writes require connectivity and server authorization.

| ID | Screen | Purpose / primary actions | Pattern |
|---|---|---|---|
| ADMIN-001 | Admin Login | Secure administrator sign-in; recovery/error states | Activation |
| ADMIN-002 | Dashboard | Shop counts, active/expiring/expired, verified revenue and pending renewals | Dashboard |
| ADMIN-003 | Shops | Search/filter by status; register or open shop | List |
| ADMIN-004 | Register / Edit Shop | Identity, contact, plan price, trial, status; save | Form |
| ADMIN-005 | Shop Details | Subscription, payment and device summary; navigate to related actions | Detail |
| ADMIN-006 | Subscriptions | Filter active/expiring/expired/trial/suspended; open shop | List |
| ADMIN-007 | Subscription Management | Verify manual payment; renew, suspend, reactivate, adjust trial/price with audit trail | Form |
| ADMIN-008 | Payment History | Filter by shop/date; view recorded payment reference, amount and verification | Ledger |
| ADMIN-009 | Devices | Generate single-use activation codes; inspect/revoke registered devices; copy code | List |
| ADMIN-010 | Admin Settings | Account security, proposed default plan settings and payment instructions | Settings |

## 4. Dialogs and bottom sheets (30 reusable concepts)
Use desktop dialogs and mobile sheets/full-screen forms as appropriate. These are interaction concepts, not necessarily distinct routes.

| ID | Interaction | Related screens |
|---|---|---|
| DLG-001 | Global search results | SHOP 003 |
| DLG-002 | Customer picker / quick add | SHOP 004,018 |
| DLG-003 | Painter picker / quick add | SHOP 004,022 |
| DLG-004 | Product picker | SHOP 004,013 |
| DLG-005 | Quantity / rate edit | SHOP 004,013 |
| DLG-006 | Discount entry | SHOP 004 |
| DLG-007 | Hold confirmation | SHOP 004 |
| DLG-008 | Discard draft confirmation | SHOP 005 |
| DLG-009 | Resume conflict / refresh | SHOP 006 |
| DLG-010 | Payment method selector | SHOP 007,018,022,027 |
| DLG-011 | Credit / balance confirmation | SHOP 007 |
| DLG-012 | Specific bill allocation | SHOP 018,022 |
| DLG-013 | Advance payment confirmation | SHOP 018,022 |
| DLG-014 | Receipt print/share choice | SHOP 008,010,018,022 |
| DLG-015 | Bill search picker | SHOP 012,013 |
| DLG-016 | Return quantity validation | SHOP 012 |
| DLG-017 | Return / refund confirmation | SHOP 012 |
| DLG-018 | Additional goods confirmation | SHOP 013 |
| DLG-019 | Correction reason / confirmation | SHOP 011,023 |
| DLG-020 | Khata adjustment / waiver | SHOP 016 |
| DLG-021 | Customer merge confirmation | SHOP 017 |
| DLG-022 | Expense category picker | SHOP 024 |
| DLG-023 | Worker settlement confirmation | SHOP 027 |
| DLG-024 | Date / range filter | SHOP 009,031 |
| DLG-025 | Cash closing difference confirmation | SHOP 030 |
| DLG-026 | Product deactivate confirmation | SHOP 034 |
| DLG-027 | PIN setup / unlock (optional) | SHOP 035 |
| DLG-028 | Sync failure / conflict details | SHOP 040 |
| DLG-029 | Backup / restore confirmation | SHOP 041 |
| DLG-030 | Admin sensitive action confirmation / code display | ADMIN-007,009 |

## 5. Home V5 approved reference
Top search + Naya Bill, four counters (today's bills, all outstanding hold bills, today's completed bills, today's return transactions), quick actions (return, additional goods, customer collection, painter payment, expense, worker payment), daily financial summary and held-bill continue list. Windows sidebar and compact status bar; mobile adaptive layout. Counters link to filtered records. Do not assume today's created minus today's completed equals all outstanding holds; date scopes differ. Financial summary must follow finalized ledger rules and distinguish returns, previous collections and current bill collections. Subscription warning when near expiry; normal active status tucked in settings/sidebar. Sync status always reachable. Home approved as concept, not final pixel specification.

## 6. Shared states and technical constraints
- Loading, empty, validation, permission denied, offline, locally saved, syncing, synced, pending, failed and conflict states. Clearly distinguish device-local completeness from cloud acknowledgement. Sync automatically on entry, reconnect, app open and remote notification; manual retry available. Do not promise background sync when OS suspends the app.
- License: per shop, all authorized devices. Manual JazzCash/Easypaisa/bank transfer verification by admin. Signed offline license; reminder 5 days and grace 3 days are proposed, not locked. Price also not locked. Expired/restricted state must preserve historical read/export and previously valid unsynced entries. Remote revocation cannot take immediate effect on disconnected devices.
- Backend Supabase Auth/PostgreSQL/RLS/RPC/Edge Functions; Flutter Drift/SQLite; custom durable sync; no standalone server. Financial operations atomic/idempotent; conflicts never silently overwrite payments. UI must not claim cloud success until acknowledged.

## 7. Token-efficient design production plan
Create just seven additional core concepts after approved Home: Naya Bill (004), Bill Details (010), Customer Khata (016), Payment Entry (018, reused for other payment types), Products List (032), Roz ka Hisaab (028), Admin Dashboard (ADMIN-002). Use these to establish reusable dashboard, billing, detail, ledger, payment, list and report patterns, plus shared form/status/settings components. Generate remaining frames using the inventory and approved design system; review exceptions rather than every repeated layout in chat.

## 8. Count and review gates
- 41 shopkeeper screen concepts + 10 admin concepts = 51 unique main concepts; 30 shared interaction concepts. If all shopkeeper concepts receive mobile and desktop frames, the baseline is 92 main frames, plus interaction variants (at least 30 reference frames; more if platform-specific). Reuse editor routes and components; actual count can decrease or increase after workflow reconciliation.
- This inventory is a planning baseline, not a new SRS. Preserve all eight previously approved business modules and twelve UX workflows. The original full SRS and workflow handover were not re-inspected in preparing this inventory; reconcile each workflow against these IDs before locking Figma scope. Do not invent new business rules or silently remove existing ones. Resolve language, exact palette, subscription policy, report definitions and device/license edge cases during design review.
- Next: approve inventory scope, design Naya Bill core concept, finalize remaining core patterns, build Figma design system and frames, clickable prototype, real shopkeeper testing, technical design/POC, development.


---

# Appendix B — Original Business & UX Handover (v1.0)

# Paint Shop Digital Bill Book & Khata — Agent Handover
Version 1.0 | 30 November 2026 | Requirements baseline, not implemented

## 1. Instructions for the receiving agent
Read this entire document before proposing changes. The owner wants a simple Pakistani paint-shop digital replacement for handwritten bill books and khata registers. All eight business modules and cross-module review are complete; all twelve UX workflows are finalized (1–7 explicitly approved, 8–12 delegated to assistant). Do not reopen settled questions or start coding. Next: screen inventory and detailed screen planning, professional mobile/laptop UI in Figma, clickable prototype, tests with real shopkeepers, feedback, then technical architecture and development. Keep user-facing language Roman Urdu only. Discuss in simple language. Treat the latest UX decisions as superseding earlier suggestions. This is a consolidated reconstruction of available project context, not a verbatim transcript; identifiers below are new handover IDs, not the original chat's numbering. Do not infer missing implementation decisions. Sample names and amounts are fictional.

## 2. Product vision and scope
P-01 Replace original customer bill and internal duplicate copy, customer udhaar register, painter commission register, expenses and daily cash register. Target shopkeepers with low computer literacy. Mobile first; laptop/tablet supported, no mandatory printer or laptop. Works during internet outages/load shedding when device has power. PKR examples. One shop per account, no branches.
P-02 Home: prominent Naya Bill; Purane Bill, Maal Wapsi, Painter Khata, Customer Khata, Kharchay, Aaj Ka Hisaab, Maal Aur Rate, Hold Bill (count); settings, selected worker, change worker, connectivity/sync status. Large readable controls, white/off-white, dark green proposed, minimal navigation, no unnecessary animation, no product photos. Progressive disclosure; reuse screens. No English/Urdu-script language selector, Roman Urdu only (familiar loanwords allowed).
P-03 Out of scope: inventory/stock, purchasing/suppliers, cost of goods/profit, product best-seller report, charts, payroll, tax engine, loyalty, customer/painter portal, payment gateway/bank integration, automated messages/reminders, recurring expenses, expense photos, separate worker logins, logo, branches. Generic Doosri Payment may record purchase cash-out but is not purchasing management.

## 3. Module PR — Products and rates
PR-01 Product name and unit required; optional brand, category, size, colour, quality, packing weight/capacity. Custom units and decimals where appropriate. Variants can have identical or different prices. Default sale rate optional; if absent enter at billing. No negative price. No wholesale/retail rate split.
PR-02 Search name, brand, size, category; frequent products quick selection. Add custom product directly on bill; optionally save in catalogue, never automatically. Quantity default 1; editable. Change sale rate without changing catalogue. Updating catalogue affects future defaults only, never historic bills. Prior customer purchase rate/date available as reference; choose old/current/custom, not permanent customer-specific price list.
PR-03 Product list shows name, variant/unit, rate; direct edit. Inactivate/reactivate, preserve linked history, no hard delete of referenced product. Catalogue cached offline. No photos or inventory.

## 4. Module BL — Billing and discounts
BL-01 Unique bill number; default date/time editable, backdated sales permitted, actual entry timestamp separate. Selected worker recorded. Mandatory shared daily opening before new billing. Customer name and mobile fields at top; search either, show matches with both, select existing. Name+mobile new profile saved with completed bill; avoid duplicates with verification. Anonymous cash allowed; name-only can be on bill, not full registered profile. Credit, partial outstanding, advance or pending refund require identifiable customer name/mobile.
BL-02 Add goods via search, frequent buttons, manual entry; quantity/rate editable; same item may occur at different rates. Sale rate required. Discount via item rate change or overall amount/final bill total; original discounts retained for later added purchases. Discount and painter small expandable buttons. Painter optional, may link later; default lump-sum commission with item option.
BL-03 Every bill opens separate payment screen. Cash and full current bill amount default. Actual payments manually recorded, not processed by app. Cash, bank, Easypaisa, JazzCash; split across multiple methods/accounts allowed; one eligible account auto-selected, multiple require correct selection. Full/partial credit. Existing customer gross due, advance, pending refund shown separately; pay current bill, combined old+new, or custom; old recovery not new sale. Advance usage requires confirmation, not cash receipt. Extra payment refund/advance with confirmation. Pending online verification can be saved pending/rejected/confirmed; only confirmed receipt counts; if goods released outstanding customer required. Actual transaction date separate from verification date; report confirmed payment on actual date. No automatic verification.
BL-04 Save -> Bill Ban Gaya -> Print / WhatsApp / Download / Agla Bill. Customer copy default for sharing, never internal commission. Printer optional. WhatsApp needs internet; offline file from cached records. Shop copy internal commission and sale less commission (not profit or cash).
BL-05 Manual hold only; no auto draft save. Held bills reopen/edit/complete/delete after confirmation; no sale, cash, commission or payment entry until completion. If actual money collected, complete bill or independently record customer advance; held bill itself cannot record payment. Unsaved work may be lost. Held deletion sync must not resurrect record (implementation acceptance requirement).
BL-06 Completed bills editable anytime with recorded history, not silent overwrites. Customer can add more goods to original bill or new bill; each appended purchase has own date/time, rate, quantity, discount and commission, old overall discount unchanged. Original date retained. Payment corrections distinct from actual refunds. Cancel completed bill reverses relevant obligations, never assumes actual money returned; preserve history. Separate return/payment statuses. No physical deletion of completed financial history.
BL-07 Purane Bill default today, latest first; Aaj/Kal/Sab/Tareekh range. Separate search fields (customer name/mobile, painter name/mobile, bill number, amount, product; payment status also supported); common fields visible, less common under Mazeed Search; combine filters. Listing customer name/mobile, painter, date/time, bill amount and outstanding; no full item/history. Open default shop copy, toggle customer copy. Four clear buttons Maal Wapis, Mazeed Maal, Paise Receive, Commission Badlein; correction/cancel below. Purana Hisaab Dekhein collapsible. Held available home and old bills. Cancelled separate filter. Cancelled bill may be hidden/deleted from listing after confirmation and pending refund cleared; financial audit preserved (soft delete); not permanent erasure. Pending-refund restriction was assistant-proposed; owner requested deletion, did not explicitly confirm restriction.

## 5. Module PC — Painter commission and ledger
PC-01 Painter name required; mobile/address/note/opening balance optional. Search by name/mobile; new painter inline from bill, existing selected without duplication. Display small old balance. Inactivate/reactivate, preserve history and outstanding. Opening balance not sale or cash. Positive payable (shop owes), negative receivable/advance (painter owes).
PC-02 Commission only against linked sale bill, no standalone commission; advance without bill permitted. Painter linked during or after bill. Default total commission; optional per item/unit, variable amount, not fixed percentage. Multiple painters via small button in commission section; separate allocations, no double counting. Undecided commission Rs 0; no warning or separate pending list. Shopkeeper decides timing of commission for credit sale. All linked bills visible including customer name/mobile/date/time, open original bill. Customer copy never shows commission; painter name optional. Internal copy shows commission and sale minus commission, not profit.
PC-03 Return/quantity reduction suggests deduction per item or proportional lump-sum (including partial packing); confirm/change, cannot exceed remaining recorded commission. Added goods prompt new commission, rate/discount changes prompt review; customer name/payment change does not change commission. Cancel reverses commission. Wrong painter correction preserves history; if already paid wrong painter, record recovery from wrong painter and payable to right painter. No separate painter return notifications.
PC-04 Painter cannot collect customer payments; only owner/worker. No offset against painter-collected customer money. Separately, painter's own personal customer udhaar can be offset with mutual consent as noncash adjustment (see CK).
PC-05 Painter list all painters, totals payable and receivable separately, name/mobile and balance. Individual khata main balance, all history, original bill links, running balance per entry, search customer/mobile/bill. Paise Dein, Advance Dein, Paise Receive always visible irrespective of balance; share khata print/WhatsApp. Amount blank with 1000/2000/5000/Poora Khata shortcuts. Cash default, other methods/accounts available, one auto-select. Optional note. Specific bill selection small button, optional; normal combined payment suggests oldest first, editable; partial/full/multiple bills. Excess payment confirmation -> advance; explicit advance without bill. New commission offsets advance/recovery, no new cash movement. Actual recovery recorded separately. If amount exceeds recovery, verify rather than silently accept. Save -> confirmation, remaining balance, print/WhatsApp receipt. Old payment correction from ledger entry; actual repayment vs correction distinguished. Split payments supported, not fully shown in demos. Offline supported. No automatic payout or painter login.

## 6. Module RT — Returns, exchanges, modifications
RT-01 Normal return from original bill; all original goods checkboxes, select multiple. Select relevant purchase entry if different rates/dates. Return maximum remaining quantity, partial/full/multiple returns; prevent full-pack and weight double counting. All selected items show Poori Packing / Adhoori Packing options (latest decision); relevant unit KG/litre/piece/custom. Known capacity converts weight to pack fraction. If capacity missing, manual unit/quantity; exact validation for unknown conversion unresolved. Discrete items cannot be physically fractional without meaningful unit; clarify in screen planning without removing approved option.
RT-02 Original sale rate and discount reference only; shopkeeper manually enters total return amount per selected line every time (latest supersedes earlier auto refund suggestion). May reduce for condition/open packing; normal reason optional. Original sale rate basis, not market rate. Earlier business rule suggested proportional discount; now show reference, do not prefill. Physical return quantity and monetary adjustment separate; full quantity may be returned with retained amount. Example 22kg bucket, 10 used, 12 returned. Return amount above original value/line entitlement not settled: earlier demo capped total bill, do not silently impose new policy; verify before implementation.
RT-03 Commission deduction suggested automatically, editable and confirmed; each painter separately. If already paid, recover actual cash or future commission offset, not fabricated cash. No unverified painter deduction on manual return.
RT-04 Exchange within return screen via Mazeed Maal Add Karein; reuse billing, new purchase at old/current/custom rate with separate actual sale date, commission optional. Original discount unchanged, return and sale separately recorded, difference settled. Additional goods without return via original bill button. Customer-approved actual goods and agreed price only; no deception or hidden substitution.
RT-05 Customer chooses manual adjustment of return credit against same-bill or other outstanding, full/partial/none; no automatic offset. Keep gross receivable and payable distinct. Example due 5000, return credit 3000: apply 3000 -> due 2000, no cash; or refund 3000 -> due remains 5000 with recorded cash out. This is a credit/allocation model: ensure updated sale and remaining bill obligations reconcile, no double credit. Cash default refund method, can use bank/wallet or different account from original; actual partial/full refund only when paid. Pending refund/advance identifiable customer required. No automatic money movement. Exchange extra payable can be paid or credit. Show separate updated sale, debt, refund, advance, actual money.
RT-06 Home Maal Wapsi button offers find old bill or Bill Ke Baghair Maal Wapsi. Manual return requires reason, item, quantity/unit, agreed value; customer identity required for outstanding; no unverified automatic commission deduction; verified historical adjustment only. Separate manual return history; correction access for unlinked returns to be planned. No supplier/stock impact.
RT-07 Save confirmation, updated bill and separate return receipt print/download/WhatsApp, no commission on customer copy. Same original bill number. History from Purana Hisaab Dekhein -> edit/cancel return, linked records adjust atomically; actual refund not magically reversed, recovery verified. Sale date preserved, return and actual payment dates independent. No time limit. Correction vs actual physical return separate.

## 7. Module CK — Customer udhaar and khata
CK-01 Registered customer name/mobile required; unique internal ID; address/note optional. Cash casual optional. Inline new profile saved when bill complete. Search name/mobile; duplicate verification, merge preserving history; erroneous merge correction after verification; no silent transaction deletion. Shared phone numbers may need verification (do not assume globally unique without decision). Inactivate/reactivate preserve balances.
CK-02 Opening balance optional when manually adding customer: old receivable, advance or pending refund/payable; not sale or cash. Gross receivable, advance and refund can coexist; never auto-net. Advance without sale, confirmed application to future purchase or old dues, refund when actually paid. Cross-bill return credit explicit confirmation. No credit limit; optional due date/overdue report, no penalty. Write-off reason required, separate from payment.
CK-03 All customers default list; totals receivable and payable, filters udhaar/advance/refund/clear; name/mobile. Profile shows separate dues/advance/refund, all transaction and bill history; click original bill. Main buttons always visible: Paise Receive, Advance Lein, Paise Wapis Dein, Naya Bill (preselected customer), Khata Bhejein. Mazeed Options: Khata Adjust Karein, edit details, write-off, merge, inactive. Painter's personal customer debt offset with consent, noncash, distinct records.
CK-04 Amount blank, quick 1000/2000/5000/Poora Khata; cash default; account select if multiple; split methods/accounts; actual online confirmation or pending state. Specific bills optional via small button; combined oldest-first suggested, adjustable. Extra above due confirmation -> advance. Separate advance action can keep existing due unchanged. Refund select advance vs return, full/partial, actual account decreases. Explicit noncash adjustment between advance and due; no cash changes. Save -> confirmation, balances, print/WhatsApp receipt, complete statement. Payment corrections from history, backdate actual payment, retain entry timestamp. No portal, automated reminders, gateways or loyalty.

## 8. Module EX — Expenses and owner transactions
EX-01 Expense name and positive amount required; quick frequent names (chai pani, bijli, kiraya, transport, safai, mazdoori); category/custom category optional under Mazeed Options, note/recipient optional; not payroll. Default cash, fully paid; amount blank. Date/time editable with actual entry timestamp. One account auto-selected, multiple explicit. Partial/pending under Mazeed Options; multiple later payments via original expense, no duplicate expense. Actual paid amount only reduces relevant account; expense accrual date differs from payment date.
EX-02 Save directly returns to expense list, not confirmation screen. Default today, latest first, total expense and actual money paid separate; date filters day/week/month/year/custom. Edit/cancel with audit; actual cash not fictitiously reversed. Standalone expense reports in system only, combined financial summary share allowed. No expense images, recurring expense automation, tax/payroll/supplier module.
EX-03 Aaj Ka Hisaab contains Personal Paise Dale (owner contribution not sale), Personal Paise Nikale (withdrawal not expense), Doosri Payment (actual cash out, compulsory reason, separate report; may include purchase payment without supplier management). Owner personal-paid shop expense records reimbursement owed; reimbursement not duplicate expense. Customer refund, painter payment, worker settlement separate from ordinary expense.

## 9. Module DC — Daily cash, worker settlement and reports
DC-01 Shared login, select worker, all workers can see full financial reports. Record selected worker and actual account holder separately; shared credentials cannot independently prove actor identity. If no workers, owner selection proposed. Payment accounts configurable cash/bank/Easypaisa/JazzCash; name/method/holder required; number/mobile/note optional. One account auto-select. First use zero balance; no import of historical payment account balances (customer/painter opening separate).
DC-02 Opening compulsory before new billing, per active owner account per shop/day; manually enter, zero allowed; previous closing reference only, no automatic carry. Shared across devices, one entry per account/day, conflicts verify. Worker-held balance carries forward regardless of opening/closing and not counted again in owner's opening. Corrections audited. After opening home. Closing optional, manual actual balances compare expected by account, difference displayed not auto-adjusted. Backdated changes recalculate historical reports, do not silently change next day's manually entered opening.
DC-03 Worker Ka Hisaab within Aaj Ka Hisaab; all workers visible, balances owed to/from shop, inactive with outstanding accessible. Paise Receive / Worker Ko Paise Dein direct buttons, amount blank, quick 1000/2000/5000/Poora Khata, cash default, actual source/destination account selection, full/partial settlement; save returns updated worker khata; history correction. Worker business funds in personal wallet only, not whole personal balance. Worker->owner or other accounts transfer recorded separately, no sale/expense/customer receipt, not double counted in consolidated cash. Transfer fee separate expense. Worker pays shop refund/expense personally -> shop owes worker; repayment separate, no duplicated expense. Actual payment date/method/account/worker/holder; reference optional. Online pending receipt not worker liability until confirmed.
DC-04 Aaj Ka Hisaab default today, filter Aaj/Kal/Hafta/Mahina/Saal/custom. Total sale separate from actual received; incoming/outgoing by category and account, opening/expected/actual/closing difference, customer recoveries/advances/refunds, painter payable/payments/recovery, expenses accrued/paid/pending, owner contributions/withdrawals, Doosri Payment, transfers, worker settlements, corrections. Painter-wise performance only; multi-painter linked sale not doubled in overall sale. No worker performance, product bestseller, graphs, note-count calculator or profit. Daily/monthly combined summary print/WhatsApp; standalone expense reports in system. Offline incomplete/stale warning with last sync, cannot know other unsynced device entries. Actual balance verification manual, no bank integration.

## 10. Module SO — Offline, account operations and backup
SO-01 Mobile-first, laptop/tablet support; one account one shop, data isolated. Mobile/password shared login; first new device internet, previously authorized offline; password recovery. Shop name required plus owner/mobile; address/extra contact optional proposed. No logo. Registered devices view/revoke; offline revocation not immediate and no guaranteed remote local wipe. Owner-specific admin permission mechanism unresolved; do not claim shared password proves owner.
SO-02 Offline all business entries including opening/closing; historical data as storage permits; only cached records accessible, warn low storage, never auto-delete unsynced, safely remove synced cache when online if needed. Automatic sync when internet and manual sync button; last synced time/unsynced count. Unique IDs, retry idempotency for all financial records, acknowledgement before synced. Conflicts show both versions actor/date/time, require shopkeeper verification; no silent overwrite, no discarded actual money. Rate updates only future sales, preserve offline sale rate. Prevent duplicate daily opening, return quantity overrun, duplicate cash entries and deleted held record resurrection across devices. Reports flag incomplete.
SO-03 Automatic online backup plus manual complete backup download; sync is not backup. Warn incomplete backup. New device restores last synced data, lost unsynced device not guaranteed. Backup format/frequency/retention, encryption and restore verification technical phase. Offline digital files from cache, WhatsApp internet required, print optional. Inactive records keep linked history; settings manage shop, workers, accounts, devices, password, sync, backup, inactive records, logout. Completed financial records corrected/cancelled with audit; only held drafts hard-delete, cancelled bills hidden as specified.

## 11. Cross-module invariants and acceptance examples
INV-01 Separate commercial sale/return value, commission accrual, expense accrual, customer receivables/payables and actual money movement. Do not treat sale minus commission as profit. Never count old debt recovery or advance usage as new sale. Never count advance received as sale until goods sold. Never count transfers as consolidated income/outgo twice. Opening balances are not new transactions.
INV-02 Actual money cannot disappear on correction/cancellation. Distinguish mistaken entry correction from actual refund/recovery. Wrong customer assignment does not silently move another customer's real payment. Wrong painter paid -> actual recovery and correct painter payable. Record actor, reason where required, transaction date and entry timestamp, verification date if relevant. Update linked entries consistently, preserve historical rates/discounts.
INV-03 Example: sale 2000, commission 500 -> customer bill 2000, internal after commission 1500, actual receipt depends on payment. No deceptive substitution; cheaper replacement only customer-approved and reflected accurately. Return original price reference, manually agreed return amount; commission deduction independently confirmed.
INV-04 Example: old due 10000 + new sale 5000, actual received 8000 -> total due 7000 if allocated to old+new; new sales only 5000, cash 8000. Advance 8000, sale 5000 -> confirmed use 5000, advance 3000, no new cash. Due 12000 and advance 5000 can coexist; explicit 3000 offset -> due 9000 and advance 2000, cash unchanged.
INV-05 Example: painter owed 15000, pays 20000 -> confirmation, 5000 advance; subsequent commission 3000 -> 2000 advance. If commission 10000 paid then return deduction 3000 -> painter owes 3000; future commission or actual receipt settles. Specific bills allocation must not silently spill beyond selected without consent.
INV-06 Example: expense 5000, paid 3000 -> expense 5000, actual cash out 3000, payable 2000; later 2000 payment no new expense. Worker receives 10000 business money, transfers 6000 to owner -> worker holds 4000; total shop funds unchanged by transfer. Owner opening excludes worker-held 4000.
INV-07 Example: return 12kg from 22kg bucket, track remaining equivalent quantity, manual agreed monetary credit, suggested proportional painter deduction. Same product bought at 2500 and 3000 -> choose relevant purchase entry. Return credit 3000 with due 5000 -> explicit apply 3000 or preserve separate payable and due; never double-credit. Refund cancellation does not restore actual cash until received.
INV-08 Offline tests: duplicate retry, two devices create same daily opening, concurrent return exceeding quantity, stale rate, pending online receipt, cancelled/held deletion synchronization, low storage, lost device unsynced data, backup restoration, historical edits after closing. All need explicit resolution or warning, no silent losses.

## 12. UX workflow register (final baseline)
W01 Naya Bill: three screens goods -> payment -> success. Search/frequent/manual; name and mobile at top; cash/full amount default but payment screen compulsory; small discount/painter buttons; lump-sum default, item option; manual product catalogue save optional. Customer previous due/advance and previous rate visible; explicit settlement. Share customer copy and next bill.
W02 Painter Commission: inline painter save/name/mobile search, small old balance, internal after-commission amount, zero undecided/no pending list, full ledger and payment action, second painter small button. Original bill is source.
W03 Purana Bill: today default, separate fields, painter in list, shop copy default, history collapsed, hold home and list, direct four actions, cancelled filter, hide cancelled after confirmation (refund restriction proposed).
W04 Maal Wapsi: original goods checkbox, manual monetary amount, full/partial packing on every selected product, suggested commission editable, exchange via add goods, cash default, manual debt allocation, home manual return entry, success updated bill and receipt, edit/cancel from original history.
W05 Painter Payment: blank amount, cash default, optional specific bill selection, excess advance confirmation, all payment buttons visible, success balance and receipt print/WhatsApp, correct from history, quick 1000/2000/5000/full.
W06 Customer Khata: all default, all payment buttons visible, blank/quick amounts, cash default, small bill selector, excess confirmed advance, direct new bill preselected, adjustment/write-off/merge under more, confirmation and receipts, optional opening during registration, correction from history.
W07 Kharcha: quick frequent buttons, optional category and partial/pending under more, save straight to list, personal contributions/withdrawals/other payment under daily account.
W08 Worker settlement (delegated): all workers, two direct payment directions, blank/quick amounts, cash default, source/destination, history, updated ledger on save, outstanding carried forward.
W09 Opening (delegated): compulsory manual per active owner account, zero allowed, reference prior close, one shared per day, worker balance separate, correction audited, then home.
W10 Closing/report (delegated): today default, all time filters, actual cash separate from sales, account and worker details, owner and other payment actions, optional closing, manual comparison/difference, print/WhatsApp combined report, no charts/profit.
W11 Products (delegated): search/list/direct rate edit, name+unit required, optional default rate/variants, custom units, add from bill, historical rate unchanged, inactive, no images/stock.
W12 Settings (delegated): shop, workers, accounts, devices, password, sync, backup, inactive, logout; Roman Urdu only, no branches/logo. No unsynced deletion.

## 13. Next work and unresolved details
Create screen inventory with entry points, back navigation, empty/loading/offline/error/confirmation states, mobile and laptop layouts, accessibility and real touch target sizing. Prepare a coherent Figma design and clickable prototype; previous chat widgets were illustrative only, did not persist data or send receipts. Validate with 3–5 real shopkeepers without training; compare manual register task time, errors and assistance. Proposed untested targets: normal cash bill 15–30 sec, painter bill 20–40, search 5–10, return 15–30, payments 10–15, expense 5–10, report 2–5. Revise with feedback. Then choose technical architecture, database, synchronization, security and backups; no stack chosen.
Open issues to resolve without silently changing scope: line-level maximum manual monetary return; unknown packing conversion and indivisible goods; exact allocation model for manually unadjusted same-bill return credit; partial packing quantity validation; specific bill payment spillover; pending online payment UI outside billing; unlinked manual return history and correction entry point; duplicate/shared mobile verification; admin authorization with shared login; backup retention/format/recovery testing; rounding precision; sync conflict resolution details and audit access after hiding cancelled bills. The requirement to clear a pending refund before hiding a cancelled bill was proposed by assistant, not explicitly approved. Confirm before locking it. No technical implementation, legal compliance assessment or user testing performed.

## 14. Suggested prompt for Claude / other agent
You are continuing my Paint Shop Digital Bill Book & Khata project. Read the attached handover as the requirements baseline. Preserve all approved business and UX decisions. Do not restart discovery or choose a technology stack yet. Start with a complete screen inventory and screen-by-screen UI planning in Roman Urdu for the actual shop interface, mobile-first and laptop-compatible. Keep normal actions simple and hide rare options. Identify only genuine unresolved conflicts; distinguish your proposals from approved requirements. After screen planning, create a professional clickable prototype and plan real shopkeeper usability testing. Maintain a versioned decision log as we proceed.


---

# Appendix C — Technical & SaaS Handover (v1.0)

# Paint Shop — Technical & SaaS Agent Handover
Version 1.0 | 30 November 2026 | Architecture selected; implementation not started

## 1. Mission and source of truth
Build an affordable digital bill book and khata system for initially 5–6 Pakistani paint shops. Each shop may operate multiple Windows laptops and Android mobiles. Billing must remain usable without internet; devices synchronize when connectivity returns. Target zero initial recurring infrastructure cost, subject to provider quotas. The product will be sold as a monthly subscription per shop.

This document is a technical and subscription addendum to Shopkeeper SRS v1.0 and Master Agent Handover v1.0. Preserve the previously finalized eight business modules and twelve UX workflows. The original documents were not re-read for this addendum; obtain them before detailed screen or implementation work. Do not silently change business rules, invent requirements or start coding before the agreed design phase.

## 2. Selected technology stack
| Layer | Decision |
|---|---|
| Shopkeeper clients | Flutter Android and Windows; Dart |
| Owner administration | Flutter Web, hosted on Cloudflare Pages |
| State and structure | Riverpod; feature-first, repository pattern |
| Device database | Drift + SQLite |
| Cloud backend | Supabase; one multi-tenant PostgreSQL project |
| Authorization | Supabase Auth, RLS, shop membership/device checks |
| Financial operations | PostgreSQL functions / RPC, atomic transactions |
| Privileged operations | Supabase Edge Functions, TypeScript only when required |
| Synchronization | Custom durable push/pull engine; Realtime as notification |
| Receipts | Flutter PDF and Printing; validate actual printer compatibility |
| Source and delivery | GitHub, GitHub Actions; direct APK and Windows installer |

Do not introduce a separately hosted Python, Hono, NestJS or Node.js backend in v1. Cloudflare Pages hosts the static admin frontend, not the business API. Supabase supplies backend APIs, authentication, database and server-side logic. Separate backend services can be reconsidered only when a measured requirement justifies them.

## 3. System architecture and data boundaries
Android / Windows Flutter app → local Drift/SQLite → sync repository → Supabase RPC / APIs → PostgreSQL. Supabase Realtime signals remote changes; the device pulls durable changes. Flutter Web admin → authenticated privileged API / RPC → the same Supabase backend.

One cloud project serves all shops. Every tenant-owned record carries shop_id, with tenant-consistent foreign keys and indexes. Never trust a client-provided shop ID alone. RLS must enforce active membership and device authorization, including reads, writes, RPC and Realtime. Use separate admin accounts with least privilege and MFA where supported. Never bundle service-role keys or license signing secrets into clients. Cross-shop access tests are mandatory.

Candidate data groups (not a finalized schema): shops, identities, devices, activation codes, plans/subscriptions, subscription payments, products, bills and bill lines, customer and painter ledgers, commissions, expenses, workers, daily closing, operation receipts, change log and audit events. Derive exact entities from approved business workflows. Use migrations, explicit constraints and indexes; avoid storing redundant financial balances without reconciliation.

## 4. Shopkeeper activation and security
No shopkeeper signup, email/password screen or daily login. First installation requires internet and a one-time activation code issued by the administrator for that shop and device. Admin generates an expiring, cryptographically random code; store only its hash and enforce single use, attempt throttling and audit. The activation function validates the code, provisions a device-bound authenticated identity/session using supported Supabase Auth mechanisms, and creates the shop/device mapping. Do not invent custom JWT signing or expose privileged credentials. Validate the supported provisioning flow in the POC.

Persist refresh credentials using platform secure storage; use appropriate local database protection and optional app PIN (not a substitute for server authentication). On reopening, go directly to Home if the local license is valid. New devices activate online and download their initial authorized dataset. Admin can revoke a lost device; enforce revocation server-side even for previously issued sessions. Remote revocation cannot erase already downloaded data while the device is offline. Show recovery/re-activation guidance for reinstall, expired credentials or failed activation. Never silently discard unsynced data.

## 5. Subscription and admin operations
Subscription is monthly per shop, shared by its authorized devices. Start with manual JazzCash, Easypaisa or bank transfer; owner verifies actual receipt and renews from the admin panel. No automatic gateway in v1. Rs. 1,500/month is illustrative only; pricing, trial length, device limits and billing calendar rules require owner approval.

Proposed lifecycle: trial (optional), active, expiring soon, grace, expired, suspended. Warn five days before expiry; allow a three-day grace period (both proposed, not approved). After grace, prevent new financial writes while preserving access to historical data, export and legitimate previously recorded unsynced operations. Renew online after payment. Do not delete or hold historical shop data hostage. Define the exact handling of late renewal, suspension, early renewal, refunds and disputed payments before implementation.

Use server-authoritative expiry timestamps and a server-signed, device/shop-bound offline license containing entitlement and offline validity bounds. Keep private signing keys server-side; client verifies with public key. Persist last trusted time, detect clock rollback where practical, and require periodic online verification. Fully offline clients cannot guarantee immediate revocation or tamper-proof expiry; choose an acceptable maximum offline period with the owner. Server revalidates every write; late uploads must be reconciled under an explicit policy rather than discarded or blindly accepted based on client time.

Admin screens: secure sign-in, overview (shops, expected recurring revenue, actual collections, pending renewals), shop list/detail, shop registration, device activation/revocation, subscription plan and renewal, payment history, audit and support. Record payment amount, currency, method, reference, verification actor/time, covered period and audit history. Renewal must be atomic and idempotent; duplicate payment references must not extend access twice. Manual payment collection may incur provider charges; zero hosting cost is not a claim of zero payment fees.

## 6. Offline-first synchronization and accounting
All core billing and khata workflows operate against local SQLite. Save local business data and its outbox operation in one transaction. Show success after durable local commit, with a visible pending-sync indicator. Each device has a stable ID; each operation and record has a globally unique ID. Use device-prefixed receipt numbers or an approved numbering scheme to prevent collisions. Use integer minor units or exact decimal arithmetic; never binary floating point for money.

Push queued operations in bounded batches with retries/backoff. Server validates tenant, device, entitlement, schema and financial rules, commits related bill, payment, ledger and commission changes atomically, and records an idempotency receipt. Repeated operations return the same outcome. Pull ordered changes using a durable server-issued cursor; include tombstones and apply atomically on device. Realtime is a hint, not a guaranteed delivery or history mechanism. Reconcile after reconnect and on app resume; support manual sync. Preserve queue across crashes and restarts.

Use version checks for mutable drafts and master data. Posted financial records are immutable except through explicit audited correction/reversal operations consistent with prior workflows. Never apply last-write-wins to balances, payments or commissions. Flag conflicts for resolution; retain original input. Two offline devices cannot know each other's current balances or inventory. Indicate stale data and pending transactions; define safe rules for shared balances, allocation and daily closing before coding. A hard global limit cannot be enforced offline without reservations or online authorization.

## 7. Hosting, backups and operations
Initial target: Supabase Free, Cloudflare Pages free static hosting, GitHub repository and Actions within quotas, direct installers (no store publishing required). No paid domain required. Verify live commercial-use terms, quotas, inactivity policy and actual usage before onboarding. Free plans have no guaranteed capacity or uptime; do not promise lifetime zero cost. Track database growth, bandwidth, auth, functions, Realtime and sync workload. Set thresholds for owner review before upgrades. Reference: https://supabase.com/pricing ; https://developers.cloudflare.com/pages/platform/limits/ ; https://github.com/pricing .

Design encrypted, access-controlled cloud database exports and per-device local backups, including pending outbox data. Store backup copies independently of the primary device/backend. Define frequency, retention, encryption keys, and recovery responsibilities with owner. Test restore to a clean environment; reconcile operation IDs and cursors to avoid duplicate transactions. Avoid logging personal/financial data or secrets. Test signed application updates and SQLite migrations without losing pending records.

## 8. Technical POC and acceptance gates
Before committing to production, prove the selected stack on actual Android and Windows devices and a staging backend. Record results, limitations and evidence; no POC has been run yet.
- Activation: valid/expired/reused code, session refresh, offline restart, reinstall and revoked device; unauthorized shop access rejected.
- Sync: two devices create bills while offline, reconnect in different order, retry duplicate requests, interrupt app during sync, resume after crash, pull missed changes; no missing or duplicate records.
- Accounting: verify exact amounts, commission, payments and ledger totals; conflicting edits and daily closing handled explicitly; partial transaction failure rolls back.
- Subscription: active, expiry, grace, clock rollback, renewal, offline renewal delay, suspension, historical export and late pending operations; duplicate renewal does not extend twice.
- Operations: measure real latency from Pakistan, storage and bandwidth; test printer, backup restore and app migration; verify free-tier eligibility. Choose measurable performance and recovery targets with owner after baseline.

## 9. Roadmap and agent operating instructions
Completed before this addendum: business module review, twelve UX workflows, shopkeeper SRS and prior master handover. Current milestone: architecture selection and initial subscription scope. Next: screen-by-screen UI/UX for both shopkeeper and admin; then professional Figma design, clickable prototype, real shopkeeper testing, detailed database/security/sync design, technical POC, development, QA and pilot deployment. A small isolated POC may be brought forward if necessary to resolve a feasibility risk; no production build is authorized yet.

For the next agent: read both previous documents plus this addendum. Identify conflicts without overwriting decisions. Keep shopkeeper UI simple, Roman Urdu-friendly and suitable for desktop/mobile, with prominent New Bill action and offline/sync status. Ask only for unresolved business policy decisions; distinguish selected architecture from proposed defaults and tested facts. Produce screen inventory, navigation, field/button behavior, confirmations, errors, empty/loading/offline states and acceptance criteria. Do not change the stack or add paid dependencies without approval. Maintain a decision log, versioned requirements and test evidence.

Open decisions: exact pricing and trial, reminder/grace and maximum offline license period, device count and roles, receipt numbering, offline shared-balance and closing rules, payment verification policy, backup retention, printer models and data migration needs. These are not blockers for initial screen planning but must be resolved before relevant implementation.

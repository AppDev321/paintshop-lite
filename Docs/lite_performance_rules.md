# Lite performance acceptance checklist

Owner target: low-end Android 6 (API 23), 1–2 GB RAM, low-end CPU, Windows POS. Existing theme and UX retained.

## Implementation
- Dedicated native Drift database isolate, one database lifecycle, explicit close on disposal. Verify thread behavior in a profile build.
- Heavy CPU-bound tasks off UI isolate, bounded work queues, no isolate-per-operation. Small arithmetic and UI validation remain on main isolate.
- Keep feature-first screens/widgets/controllers/repositories; use cases only for complex workflows. No speculative abstractions.
- Minimal schema and indexed, paged queries. No accounting engine, worker financial tracking or unnecessary SQL procedures.
- Bill creator is the only user-facing worker attribution requirement. Preserve history of bills and real payments, not separate worker ledgers.
- Audit SDK/plugin minimum Android versions and 32-bit ARM release build support. Existing modern Flutter SDK cannot be presumed to run API 23. Do not lower minSdk blindly or downgrade security packages without review.

## Acceptance (pending tests)
1. Build/install release APK on API 23 and API 24+; verify native libraries and plugin behavior. If API 23 cannot be supported securely, report the blocker for owner decision.
2. Profile startup, bill creation, product search, reports, scrolling, PDF and reconnect on low-RAM hardware; record frame timings, peak memory and latency with representative data.
3. Verify local database isolation, lifecycle cleanup, transaction atomicity and no main-isolate blocking database work.
4. Verify offline billing, reconnect/idempotency and shop isolation. Test Windows separately.
5. Record actual results; no performance claims until measured.

References: https://docs.flutter.dev/reference/supported-platforms ; https://flutter.dev/blog/whats-new-in-flutter-3-35 ; https://pub.dev/documentation/drift_flutter/latest/drift_flutter/DriftNativeOptions-class.html

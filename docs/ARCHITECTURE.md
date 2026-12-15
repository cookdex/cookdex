# Architecture and data

`flutter/lib` contains the Material 3 application, controllers and platform adapters. `flutter/rust/core` owns validation, recipes, SQLite storage, shopping arithmetic, ZIP backups, snapshots and LAN sync. `flutter/rust/bridge` exposes the typed flutter_rust_bridge API. Generated bindings are committed; the test-only `probe` crate never ships in app packages.

Android Kotlin adapters provide local platform integrations, permissions, secure storage and sharing. Windows C++ adapters provide desktop integration and HTTP imports. ZXing decodes QR invitations locally. Tests use generated recipes, mock services and loopback servers; no Gemini key is required.

## Interchange

In 1.11, recipes use schema 3, SQLite uses layout 3 and sync uses protocol 6. All devices moving from 1.10.5 must update to sync again. Pairings carry over. Before upgrading a layout 2 database, cookdex verifies and retains a local backup that includes history and unresolved conflicts. Older versions refuse to open the upgraded database.

Recipe IDs survive ZIP restore and sync. Recipe ZIPs and snapshots store schema 2 recipe data with a separate nutrition extension and optional local shopping category setup. Earlier ZIPs and snapshots still restore. Version 1.10.5 reads new ones without nutrition. Shopping rows and credentials stay outside recipe ZIPs. Readable Text v1 also carries optional nutrition. Earlier text exports still import.

Android phone backups use version 2. Version 1.11 restores both versions 1 and 2. Version 1.10.5 refuses version 2. Phone backups can include shopping rows and selected settings. They omit Gemini keys, pairings, timers and Sous Chef preferences.

## Optional features

Nutrition belongs to the recipe revision. Estimates combine a bundled food table with Gemini responses. The app can also keep site values or numbers entered offline. Timers run locally on each device. Android schedules alarms and Windows handles them while the app is open. Sous Chef keeps conversations and prepared photos in memory. Saving a reviewed edit uses normal recipe storage and sync.

## Compatibility checks

Synthetic fixtures in `flutter/rust/core/tests/fixtures/compatibility` exercise earlier recipe ZIP and text formats. Native phone backup tests generate synthetic archives. The core validator is the authority for all recipe ingress. Database files are local and must never be copied between running apps as a sync mechanism.

## Sync and identity

Devices pair using a one-use invitation and exchange permanent credentials inside an encrypted Noise session. Paired devices may change and delete recipes. Conflicts and deletions propagate through recipe-level sync. Sync is foreground-only on Android and runs while the Windows app is open, including minimized. Protocol mismatches refuse sync and require an update; stored recipes remain intact.

Production uses `com.sylph.cookdex` and port 47831. Dev uses `com.sylph.cookdex.dev` and port 47832, with distinct authenticated domains and local data. Profiling uses the permanent separate `com.sylph.cookdex.dev.profile` identity. The build wrapper selects native identity, Dart identity and Rust sync features together.

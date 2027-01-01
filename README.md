# productivity_tracker
lets test

A new Flutter project.
Accounts are created by an administrator in the app (Users), or in the Platform
Console. No login details in this file: everybody with the repository reads it.

A "bucket" = one unique (organization, machine, part)
## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Which server a build talks to

Production, unless the build names another one:
`flutter build web --dart-define=API_BASE_URL=https://host` (only the host; on
Cloudflare set the build variable `API_BASE_URL`). Such a build carries a TEST
ribbon.

## Usage analytics (event tracker)

`lib/core/telemetry/telemetry.dart`, using the in-house `vistar_event_tracker`
SDK (vendored in `packages/`, see its `VENDORED.md`). Read in the Platform
Console under Analytics > Event tracker.

Off unless the build gets both `ET_APP_ID` and `ET_WRITE_KEY` (Cloudflare
build variables; `cloudflare-build.sh` passes them on). For an APK:
`flutter build apk --dart-define=ET_APP_ID=dpl_app --dart-define=ET_WRITE_KEY=wk_...`.
Optional `ET_BASE_URL` sends a test build's events elsewhere (UAT, local).
Register the app and get its write key in the Platform Console, Settings >
Event tracker (the key only allows adding events).

Sent: screen views by route pattern (ids replaced), sign-in / sign-out (the
user as `dpl:<id>` with role and organisation code), named actions from
successful API writes (`plan_created`, `item_started`, `label_printed`,
`pallet_closed`, `trip_created`, `dispatch_slip_created`, `slip_pdi_approved`,
... see `_actions`), failed API calls (5xx / no connection) and client errors.
Never sent: request or response bodies, names, emails, part numbers,
quantities. Events are queued offline and sent in batches.

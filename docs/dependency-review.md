# Dependency review schedule (Hermes Prime)

Exact-pinned sensitive dependencies (pin = resolved lock version, never the
caret floor; review date 2027-01-18):

| Package | Pin | Why sensitive |
|---|---|---|
| dartssh2 | 4.1.0 | SSH terminal, remote credentials |
| flutter_secure_storage | 10.3.4 | Credential storage |
| cryptography | 2.9.0 | Config backup encryption |
| crypto | 3.0.8 | Hashing across services |
| web_socket_channel | 3.0.3 | Gateway transport |
| http | 1.7.0 | Redirect/header behaviour |
| html | 0.15.8 | Inert preview DOM parser |
| flutter_local_notifications | 22.3.3 | 23.2.0 HOLD until Flutter/Dart/compileSdk/AGP toolchain proven |

Cadence:
- Weekly: `flutter pub outdated` + pub.dev advisory check for pinned set.
- Monthly: changelog review for pinned set; bump one dependency per commit
  with lockfile allowlist diff and subset tests.
- CVE high/critical in pinned set: assess within 24h, patch or mitigate
  within 72h.
- Quarterly: full dependency audit against upstream Ares.

CI runs `flutter pub get --enforce-lockfile` everywhere; a lockfile change
must land in the same commit as its pubspec change.

## Notifications upgrade-install smoke (spec, NOT yet run on a phone)

Per major bump, on a real device with the previous release installed:
1. Upgrade-install over existing app (same package/signer), data intact.
2. Notification permission state preserved; no re-prompt on passive check.
3. Tap cold / warm / killed-process notification routes correctly.
4. Existing channels and notification IDs unchanged; old notifications
   still cancel by ID.
5. Approval actions (approve/deny) still foreground the app.

Status 2026-12-18: spec only, zero phone smoke claimed.

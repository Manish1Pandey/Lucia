# Redaction hook and in-app log viewer: what each option has (2026-12-19)

Checked against source: Lucia (`packages/lucia/lib/src/core/services.dart`,
`observer.dart`, `packages/flutter_lucia/lib/src/log_view.dart`), talker
5.3.0 / talker_flutter 5.3.0, sentry 10.9.0 / sentry_flutter 10.9.0 (pub
cache). The other options (bloc+logger, riverpod+logging, GetX,
Crashlytics) have neither a redaction hook nor an in-app viewer.

## Redaction

| Where personal data is hidden | Lucia (`Lucia.redact`, one function) | Sentry | talker |
|---|---|---|---|
| Log line messages | yes | `beforeSendLog` (separate callback) | no hook |
| Log line data fields | yes | inside `beforeSendLog` | no hook |
| Crash breadcrumbs | yes (same redacted record) | `beforeBreadcrumb` (separate) | no hook |
| Crash reason and context | yes | `beforeSend` (separate) | no hook |
| Analytics parameters | yes | n/a (no analytics) | n/a |
| Store-change lines, exported transitions, DevTools | yes | n/a | no hook |
| In-app viewer lines | yes (already redacted) | n/a (no viewer) | no hook |
| Callbacks the app must write | 1 | 3 to 4 | n/a |

## In-app viewer

| Feature | Lucia `LuciaLogView` | talker `TalkerScreen` | Sentry |
|---|---|---|---|
| Live list | yes | yes | no viewer |
| Text search | yes | yes | - |
| Filter by lowest level | yes | by log type keys | - |
| Count per level on the filter | yes (new) | in TalkerMonitor screen | - |
| Filter by source (store type / tag) | yes | type keys only | - |
| Pause while the app keeps logging (+N missed) | yes | no | - |
| Newest first | yes (new) | yes (reverse) | - |
| Copy one line | yes, tap (new) | yes | - |
| Copy / share the filtered lines | yes | yes (copy all, copy filtered, share file) | - |
| Structured export (JSON) | yes, long-press Share (new) | no | - |
| Store changes shown even when the log filters them | yes (transitions) | no | - |
| Works without Material | yes (widgets only) | needs Material | - |
| Off in release builds: no buffer, sink or observer created | yes (`LuciaLogOverlay`) | app's choice | - |
| Collapse/expand long entries | no | yes | - |

Count (rows above, yes only): Lucia redaction 7/7 with one callback;
Sentry 4 channels with 3-4 callbacks; talker 0. Viewer: Lucia 13 of 14,
talker 8 of 14 (counting its type-key filter and monitor counts as yes),
Sentry 0.

Tests: `packages/flutter_lucia/test/log_view_test.dart` (level counts,
newest first, tap to copy with redaction, JSON export, transition JSON).

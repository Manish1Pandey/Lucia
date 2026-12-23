<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_router-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_router-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.8.0

First public release. Versions 0.6 and 0.7 were internal; their features are
listed below.

- `Tabs(heroes: false)` and `Shell(heroes: false)`: the tabs' or shell's
  navigators get no hero controller, so no `Hero` flies there and no push or
  pop checks the page being left for heroes. For apps without heroes in
  their tabs. The default (`true`) keeps today's behaviour; the root
  navigator keeps the app widget's hero controller.
- Android: one "can the app handle back" signal
  (`SystemNavigator.setFrameworkHandlesBack`, a platform message) per batch
  of navigator changes instead of one per change: a push and a pop now send
  3 messages, as `Navigator.push`/`pop` do, instead of 10. The value the
  platform ends with is unchanged.
- The snack-bar clearance no longer asks for an extra frame when it
  measures during a frame.

- Typed screens without code generation: `Screen('/', () => const Home())`,
  typed path parameters.
- Navigation from anywhere: `nav.go`, `nav.push` (with a result), `nav.back`.
- Nested screens and deep links; the whole stack (tabs and pushed screens)
  in browser history.
- Guards that follow your stores and re-run when they change.
- Screen stores: created when a screen opens, disposed when it closes.
- `Tabs` and shells that keep each tab's stack.
- Dialogs, sheets and snack bars without a `BuildContext`.
- Per-screen and default transitions; `notFound` page.
- Logging, crash breadcrumbs and screen-view analytics for every change.
- State restoration without setup; system and app bar back handling.
- Screens changeable at runtime; `nav.location` and `nav.stack` for tests.
- Typed query parameters (`Query<int>('page')`), one canonical URL per
  screen, `*rest` paths, case and trailing-slash options, `#fragment`s.
- Guards redirect by screen or URL and return to the deep link after
  sign-in (`to.detour`); `guardPriority`; leave guards (`leave:`,
  `LeaveGuard`) for back gestures, browser back and `go`.
- Page lifecycle callbacks: `onEnter`, `onBuilt`, `onLeave`, `onDispose`.
- `root: true` screens over the tab bar, `backUntil`, `pushAndClear`,
  `remove`, navigation by name, `preventDuplicates`.
- `onError` and an error page; `extra` that survives a refresh
  (`extraCodec`); `context.navState`.
- Your own `Page` classes (`pageBuilder`), see-through pages (`opaque`,
  `barrierColor`), `isDialogOpen` and `closeOverlays`.
- Navigator observers, the root navigator key, `navigatorKey` and
  `navigatorKeys` for shells and tabs; one `restorationScopeId`.
- Platform page transitions with the iOS edge swipe and Android
  predictive back, painted by one render object (no widget rebuilds per
  frame).

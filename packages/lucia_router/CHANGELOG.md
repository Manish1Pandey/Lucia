<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_router-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_router-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.8.2

- Formatting only: `lib/` now matches `dart format` (pub.dev static analysis).

## 0.8.1

- `autoEndDetour` no longer opens the detour screen again (dropping an
  extra query) on every guard input change when its path value is a custom
  `Param` type without `==`: path values are compared as written.
- A `backTo`, `remove` or tab reset waiting on an async leave check now
  replaces an older `push` or `go` whose async guard answers first; when
  the leave check says no, that older navigation lands.
- A store-driven recheck or `refresh()` held back while a `go` waited for
  a slow async guard now runs when a navigation that changes nothing (a
  guard saying `Nav.stay`, a leave check saying no) replaces that `go`:
  after sign-out the guarded screen moves on instead of staying.
- A `backTo`, `remove` or tab reset now always replaces a `go` still
  waiting for its async guard; before, with no leave check registered,
  the old `go` landed on top once its guard answered.
- `closeOverlays()` now closes every dialog and sheet screen when one of
  them has an async leave check that says yes; before, the one still
  asking stayed open because closing the others cancelled it. They now
  close as one change: if a leave check says no, none of them close.
- A navigation replaced by a newer one while its slow async guard still
  waits no longer holds back store-driven rechecks and `refresh()`: after
  sign-out a guarded screen already showing moves on at once.
- A `backTo`, `remove` or tab reset that a leave check refuses no longer
  cancels a recheck or a `go` still waiting for its async guard.
- A path value starting with `%` that has non-ASCII text (`tag('%é')`,
  `files('a/%日本')`) opens its screen again instead of the not-found page.
- URLs written by earlier releases for values starting with `%` (such as
  `/tags/%25off` or `/tags/%2541`) open that value again. Only the exact
  escapes now written (`%25`, `%252E`, `%252E%252E`, and `%2525...`) read
  differently: an old `/tags/%25` now opens `tag('')`, not `tag('%')`.
- `autoEndDetour` no longer re-opens the sign-in screen (dropping an extra
  query such as `mode=otp`) when a guard input changes while still signed
  out and the detour URL is written differently from what the guard writes.
- Path parameters (and `*rest` pieces) that are empty, `.` or `..`, such
  as `tag('..')`, `files('dir/')` or `files('')`, no longer make `go` or
  `push` throw: they are written escaped (`%25`, `%252E`, `%252E%252E`;
  a plain `%2E` is a dot segment to `Uri` and browsers) and read back to
  the same value, so the intended screen opens from `go`, deep links and
  browser URLs. A value starting with `%` has its `%` written as `%2525`.
  This replaces the `ArgumentError` entry below.
- `autoEndDetour`: once the guards no longer send the interrupted location
  back to the detour screen (for example after sign-in), the detour ends by
  itself: to that location when allowed, else to wherever its redirects
  lead (with the usual loop limit), instead of staying on the sign-in
  screen. It stays while the location still resolves to the detour screen,
  and when its guard fails (even if `onError` sends it elsewhere).
  This replaces the `autoEndDetour` entry below.
- A guard recheck still running when the user goes back (pop, back button,
  tab reset) no longer applies its answer to the screen now shown: it is
  dropped and the location now shown is checked instead (FR-58).
- An error page that was the only page now recovers with the screen's
  parent screens, as `go` shows it (FR-55), so back still works.
- Guards that run after an async guard in the same chain (for example a
  screen guard after an async `Nav.guard`) are now followed: a store they
  read before their own `await` changing runs the guards again and
  redirects (FR-58).
- An error page shown because a guard threw now goes away once the guard
  stops throwing, on the store change or on `refresh()`: the screen shows in
  place of the error page, keeping the stack below it (inside a shell or
  tab below, it opens there, as a push of it would).
- Guards keep following the stores they read before an `await`: once an
  async guard answered (on a navigation or a recheck), a sync guard's reads
  were dropped, so signing out no longer redirected away (FR-58).
- A navigation that does not change the screen (refused with `Nav.stay`,
  stopped by a leave check, replaced by a newer one, or a tab switch whose
  guard says stay) no longer stops the router from guarding the screen
  still shown.
- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.
- A nested screen whose parsed value has no URL of its own (for example a
  trimming `Param` reading `/items/%20/edit`) now opens with its parent
  below it, instead of `goUrl` or a deep link throwing an `ArgumentError`
  and leaving an empty stack.
- `nav.refresh()`, a store change, or back onto a pushed error page (a
  guard that threw) now keeps the stack below it instead of replacing the
  whole stack with that error page.
- A URL whose `*rest` value holds an empty, `.` or `..` piece (through an
  encoded slash, such as `/files/a%2F..%2Fb`) now shows the not-found page
  instead of throwing an `ArgumentError` from `goUrl` or a deep link.
- `TabsView.select` to a tab not yet open (or whose guard redirects) now
  goes on when a removed screen's async leave check answers yes.
- Navigating to a screen (not a URL) with a path parameter whose text is
  empty, `.` or `..` (or a `*rest` value with such a piece, such as
  `a/../b` or `dir/`) now throws an `ArgumentError` instead of opening
  another screen.
- `autoEndDetour`: the detour screen stays while the interrupted location
  is unknown or its guards still redirect elsewhere; it ends only when they
  allow it (or send it on to the next detour).
- Back (or a pop, `backTo`, `remove` or a tab reset) onto a screen lower
  in the stack runs that screen's guards, so after sign-out a guarded screen no longer shows again.
- `nav.refresh()` (or a store change) on a pushed not-found page keeps the
  stack instead of replacing it with that page.
- An async leave check that answers after `Nav.dispose()` no longer uses
  the disposed router.
- A browser navigation behind an async guard no longer reports the old
  location to the browser while it waits (no stray history entry).
- `refresh()` or a store change no longer cancels a tab switch, `backTo`,
  `remove` or tab reset waiting for an async guard or leave check.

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

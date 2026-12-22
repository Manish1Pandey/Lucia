<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Flowboard: functional spec

Flowboard is a team task board with a focus timer and insights. It exists to test every
part of Lucia 0.6 in one real, animated app:
- state;
- widgets;
- router;
- network;
- log, analytics and crash reporting;
- persistence and undo.

It runs against its own server, which keeps its data in SQLite. There is no mock data
anywhere: the only data that exists is what users enter through the app.

## 1. Who uses it
A person on a small team who tracks tasks on a board, runs focus sessions, and looks at
what got done.

## 2. Can do
1. **Accounts.** Sign up (name, email, password) and sign in. The account stays signed in
   across restarts until sign-out. Signing out anywhere returns to the sign-in screen.
2. **Board.** Three columns: To do, Doing, Done.
   - Create a task (title, notes) from a sheet.
   - Drag a task between columns. The card follows the finger, and the target column
     lights up.
   - Every move is saved to the server. Undo is offered in a snack bar and undoes the
     move on the server too.
3. **Task detail** (`/tasks/:id`).
   - The card grows into the page (hero).
   - Edit the title and notes.
   - Add, tick and remove checklist items, with animated insert and remove.
   - Delete the task, after a confirm dialog that has its own URL.
4. **Search.** As you type, it searches titles and notes on the server. It waits for a
   pause in typing, and the latest answer always wins. Results animate in.
5. **Focus.** A 25-minute focus timer (5 in quick mode) with an animated gradient ring.
   You can start, pause and reset it, and pick a task to focus on. A finished session is
   saved to the server. The timer keeps running while you switch tabs.
6. **Insights.** From the server:
   - tasks done per day for the last 7 days, as bars that grow in;
   - the status split, as an animated donut;
   - focus minutes today and this week, as numbers that count up.
7. **Profile.** Change the display name, which is saved to the server. Choose the accent
   (teal or violet) and quick focus mode; both are kept on the device. Sign out.
8. **Offline.** When the server can't be reached:
   - an animated banner says so;
   - lists keep the last data they loaded;
   - saving shows an error with a retry.
9. **Log, analytics, crashes.**
   - The app logs according to its environment.
   - Product events go to the server in batches: sign up, task created and moved, focus
     finished.
   - Errors go to the server's crash table.
   - All three can be read back through the server API.
10. **Web.** It runs in a browser. Every screen has a URL, deep links work, and back,
    forward and refresh keep the stack.

## 3. Cannot do (out of scope, absent rather than stubbed)
- Several teams, sharing, invitations.
- Live updates pushed from the server: the board reloads when opened or refreshed.
- Password reset by email.
- Attachments.

## 4. Server API (JSON over HTTP, `Authorization: Bearer <token>`)

| Method and path | Purpose |
|---|---|
| `POST /auth/signup` | `{name, email, password}`, returns `{token, user}` |
| `POST /auth/signin` | `{email, password}`, returns `{token, user}` |
| `POST /auth/signout` | Ends the session |
| `GET /me`, `PATCH /me` | The user; change the name |
| `GET /tasks?status=&q=` | List tasks; `q` searches titles and notes |
| `POST /tasks` | Create a task |
| `GET /tasks/:id` | One task with its checklist |
| `PATCH /tasks/:id` | Title, notes, status, position |
| `DELETE /tasks/:id` | Delete a task |
| `POST /tasks/:id/items` | Add a checklist item |
| `PATCH /items/:id`, `DELETE /items/:id` | Change or remove an item |
| `POST /focus` | `{taskId?, minutes}`: a finished session |
| `GET /stats` | Done per day for 7 days, the status split, focus minutes today and this week |
| `POST /events` | A batch of analytics events |
| `POST /logs` | A batch of log lines |
| `POST /crashes` | One error report |
| `GET /events`, `GET /crashes` | Read back (the user's own) |

Passwords are stored as PBKDF2-HMAC-SHA256 with a random salt. Tokens are random 32-byte
values stored hashed (SHA-256). Every query is scoped to the signed-in user.

## 5. Build steps and acceptance checks

1. **Server.** Every endpoint works against SQLite. Tests run over real HTTP: auth,
   scoping (one user can't read another's tasks), validation errors, stats arithmetic,
   search. Data survives a restart.
2. **App state.** Stores wired to the server through `lucia_net`. Unit tests run against
   the real server: sign in, load, move with undo, search ordering, focus save, offline
   then retry.
3. **Screens and animation.** All screens and the router. Widget tests cover the guard
   redirect, tabs keeping state, hero detail, the delete dialog's URL, the create sheet's
   result, drag-to-move, checklist animations, and the timer ring advancing frame by
   frame.
4. **End to end.** One test drives the whole app against a freshly started real server:
   sign up, create, drag, undo, detail, checklist, search, focus (quick mode), insights,
   profile, sign out, sign in again (data still there), and offline (server stopped).
5. **Web.** A release web build, checked in headless Chrome: deep link, back, forward,
   refresh, and screenshots of each screen, looked at for layout and theme.
6. **Look.** LangChain style:
   - background `#07090D`;
   - accent gradient `#2FE3C8` to `#7C66FF`;
   - fonts Manrope (headings), Inter (body) and JetBrains Mono (numbers), bundled with
     the app;
   - subtle motion.

## Verification (2026-12-18)

| Level | How | Result |
|---|---|---|
| Server API | `cd server && dart test` (real HTTP, in-memory SQLite) | 12/12 |
| App state | `cd app && flutter test test/state_test.dart`, stores against a real in-process server | 19/19 |
| Screens | `flutter test test/screens_test.dart`, live binding, real server, real sockets | 9/9 |
| End to end | real `main()` in a macOS build against `bin/server.dart` (see `integration_test/app_test.dart`) | 1/1 journey, telemetry checked in the DB |
| Web | release build in headless Chrome, `node tool/web_check.mjs` | 16/16, no console errors |

Bugs found and fixed while testing: board card counts lost after checklist
changes; Undo snack bar never timing out (blocked every later message);
dragged card unmounted mid-drag (drop lost); accent swatch shadow assert
(curve overshoot); bar chart 1.2 px overflow; ink hidden inside cards;
sign-in heading misaligned; wide-screen line length. In Lucia: expected
network errors were filed as crashes (`ReportableError`), `Nav.dispose`
touched the binding, and a late route callback notified a disposed router.

Not verified: Android and iOS devices (both were connected; nothing was
installed on them), process death on a phone.

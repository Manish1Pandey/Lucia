<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">Lucia: your first 5 minutes</h1>

<p align="center"><b>Keep a number, show it, change it, test it: four steps, five minutes.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Getting%20started-D3F36B?style=flat" alt="Getting started"> <img src="https://img.shields.io/badge/read-5%20min-1C3C3C" alt="5 min read"></p>

---

**Contents**

- [Step 1. Keep a number](#step-1-keep-a-number)
- [Step 2. Show it on the screen](#step-2-show-it-on-the-screen)
- [Step 3. Change it](#step-3-change-it)
- [Step 4. Test it](#step-4-test-it)
- [Done. What next?](#done-what-next)

You will do four small things: keep a number, show it on the screen,
change it, and test it. Each step adds one new idea.

Every code sample is a whole file. Copy it into the file named above it,
and it runs.

You need a Flutter project. Make one with `flutter create my_app`.

Next, add Lucia to the project. Open `pubspec.yaml` and add this line
under `dependencies:`, indented like the `flutter:` line there:

```yaml
  flutter_lucia: ^0.8.0
```

Then run `flutter pub get` in the terminal. It downloads Lucia from
pub.dev, the public site where Dart packages are shared. (Running
`flutter pub add flutter_lucia` does both steps for you.)

`flutter_lucia` already includes the core `lucia` package, so you add
nothing else. To get Lucia from GitHub instead, see the guide's
[Install](guide.md#install) section.

## Step 1. Keep a number

A **cell** is a box that holds one value.

To make a cell, write `.cell` after a value. `0.cell` is a box that holds 0.

To read what is in the box, write `.value` after the box's name:
`count.value`.

To put a new value in the box, write `count.value = 5`.

Replace all of `lib/main.dart` with this. Then run `flutter run` in the
terminal:

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  final count = 0.cell; // a box that holds the number 0
  print(count.value); // prints 0
  count.value = 5; // put 5 in the box
  print(count.value); // prints 5
}
```

That is all a cell is. The terminal shows `0`, then `5`. The app's
screen stays empty: this step draws nothing yet. Stop the app with `q`.
(The editor may mark `print` with a hint that apps should not print. You
can ignore it in this step.)

This is the only import Lucia needs: `flutter_lucia` brings in all of
Lucia.

## Step 2. Show it on the screen

A **widget** is one piece of a Flutter screen: a text, a button, a box.

`Watch` is a widget that draws its text from a cell. When that cell changes,
`Watch` **draws itself again** by itself. You never tell it to update.

Replace all of `lib/main.dart` with this. Run the app with `flutter run`.
The screen shows `Count: 0`:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell;

void main() => runApp(const CounterApp());

class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Watch((context) => Text('Count: ${count.value}')),
  );
}
```

`CounterApp` is the app's screen. Flutter calls its `build` part to draw it.
`runApp` starts the app.

`Directionality` only tells Flutter that text reads left to right. This
small example does not use `MaterialApp` (Flutter's standard app wrapper),
so it needs this line. A normal app uses `MaterialApp` and does not need it.

## Step 3. Change it

When you change the cell, the text changes too. You do not have to do
anything else.

This step adds a button. Replace all of `lib/main.dart` with this. Run the
app and tap "Add one":

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

final count = 0.cell;

void main() => runApp(const CounterApp());

class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Column(
      children: [
        Watch((context) => Text('Count: ${count.value}')),
        GestureDetector(
          onTap: () => count.value++,
          child: const Text('Add one'),
        ),
      ],
    ),
  );
}
```

`count.value++` adds one to the number. (`++` means "add one".) It is the
only line that changes the number.

`Watch` sees the change and draws the text again: `Count: 1`, `Count: 2`,
and so on.

`Column` puts its children one under another. `GestureDetector` is a box
that runs code when it is tapped. The button is text inside a
`GestureDetector`.

## Step 4. Test it

A test does what you would do by hand: show the screen, tap, look at the
result.

Make a file named `test/counter_test.dart` and put this in it. Replace
`my_app` with your project's name. It is the `name:` line at the top of
`pubspec.yaml`. Then run `flutter test` in the terminal:

```dart
import 'package:flutter_test/flutter_test.dart';

import 'package:my_app/main.dart';

void main() {
  testWidgets('tapping "Add one" adds one', (tester) async {
    count.value = 0; // start from a known number
    await tester.pumpWidget(const CounterApp());
    expect(find.text('Count: 0'), findsOneWidget);

    await tester.tap(find.text('Add one'));
    await tester.pump();

    expect(find.text('Count: 1'), findsOneWidget);
  });
}
```

- `tester` is the helper that shows and taps the screen for you.
- `pumpWidget` shows the screen.
- `tap` presses the button.
- `pump` lets the screen draw again after the change.
- `expect(...)` checks something. If it is not true, the test fails.
- `await` means: wait for this line to finish before the next one.

The `import` of `main.dart` brings in `count` and `CounterApp`. That is how
the test can set the number and show the screen.

You add nothing to `pubspec.yaml` for this step. The testing tools come
with Flutter.

## Done. What next?

You now know the core of Lucia: a cell holds a value, `Watch` shows it,
setting `.value` changes it, and a test taps and looks.

Want the number to stay after the app is closed and opened again? Change
`final count = 0.cell;` to `final count = PersistedCell('count', 0);`.
That is the whole change: Lucia saves the number on the phone (in the
browser on the web) and reads it back next time. `'count'` is the name
it is saved under. Your test still passes as it is: tests save to
memory, never to the phone.

When one number is not enough, the next tool is a `Store`. A store is a
class (a blueprint for an object). It keeps a value and the functions that
change it.

Use a store when a screen needs a list, a loading spinner (a "please wait"
circle), or logic of its own.

Section 1 of the [guide](guide.md) shows how to write one. Read it next.

---

**Where next:** [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)

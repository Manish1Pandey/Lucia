import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_router/lucia_router.dart';

import 'app.dart';
import 'platform.dart';
import 'stores.dart';
import 'ui.dart';

const _tabs = ['home', 'forms', 'data', 'live', 'settings'];

/// The frame around the tabs: a bottom bar when narrow, a side rail when
/// wide (rotation and window size change it).
class Frame extends StatelessWidget {
  const Frame({required this.app, required this.tabs, super.key});
  final KitchenApp app;
  final TabsView tabs;

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 700;
    Widget tab(int i, String name) => Expanded(
      child: GestureDetector(
        key: ValueKey('tab-$name'),
        behavior: HitTestBehavior.opaque,
        onTap: () => tabs.select(i),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Watch(
            (_) => Text(
              t('tab.$name'),
              style: TextStyle(
                color: i == tabs.index ? p.accent : p.muted,
                fontWeight: i == tabs.index ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
    final strip = Container(
      key: ValueKey(wide ? 'rail' : 'tabbar'),
      color: p.surface,
      width: wide ? 110 : null,
      child: SafeArea(
        top: wide,
        right: false,
        child: wide
            ? Column(children: [for (final (i, n) in _tabs.indexed) tab(i, n)])
            : Row(children: [for (final (i, n) in _tabs.indexed) tab(i, n)]),
      ),
    );
    // Snack bars show above the bottom bar, never over it. (A side rail
    // needs no clearance: snack bars sit at the bottom beside it.)
    final bar = wide ? strip : SnackClear(child: strip);
    return ColoredBox(
      color: p.background,
      child: wide
          ? Row(children: [bar, Expanded(child: tabs.view)])
          : Column(children: [Expanded(child: tabs.view), bar]),
    );
  }
}

/// A row of widgets that wraps.
Widget row(List<Widget> children) => Wrap(children: children);

class HomeScreen extends StatelessWidget {
  const HomeScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) {
    final nav = app.nav;
    return KsPage(
      title: 'Home',
      children: [
        Watch(
          (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Count ${app.counter.state}', key: const ValueKey('count')),
              Text('Opens ${app.opens.state}', key: const ValueKey('opens')),
              Text('Result ${app.lastResult.state ?? '-'}', key: const ValueKey('last-result')),
              row([
                Btn('+1', key: const ValueKey('inc'), onTap: () => app.counter.add(1)),
                Btn('-1', key: const ValueKey('dec'), onTap: () => app.counter.add(-1)),
                Btn('Undo count', key: const ValueKey('undo'), onTap: app.counter.canUndo ? app.counter.undo : null),
                Btn('Redo count', key: const ValueKey('redo'), onTap: app.counter.canRedo ? app.counter.redo : null),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text('Notes'),
        _NoteAdder(app),
        Watch(
          (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, n) in app.notes.indexed) Text(n, key: ValueKey('note-$i')),
              Text('${app.notes.length} notes', key: const ValueKey('note-count')),
              row([
                Btn('Undo note', key: const ValueKey('notes-undo'), onTap: app.notes.canUndo ? app.notes.undo : null),
                Btn('Redo note', key: const ValueKey('notes-redo'), onTap: app.notes.canRedo ? app.notes.redo : null),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 8),
        row([
          Btn('Detail 7', key: const ValueKey('open-detail'), onTap: () async {
            final r = await nav.push<String>(app.detail(7));
            app.lastResult.value = r ?? 'null';
          }),
          Btn('About', key: const ValueKey('open-about'), onTap: () => nav.push<void>(app.about)),
          Btn('Sign up', key: const ValueKey('open-signup'), onTap: () => nav.push<void>(app.signUp)),
          Btn('Secret', key: const ValueKey('open-secret'), onTap: () => nav.push<void>(app.secretScreen)),
          Btn('Unlock', key: const ValueKey('unlock'), onTap: () => app.unlocked.value = true),
          Btn('Dialog', key: const ValueKey('show-dialog'), onTap: () async {
            final r = await nav.dialog<bool>(const _AskDialog());
            app.lastResult.value = 'dialog $r';
          }),
          Btn('Sheet', key: const ValueKey('show-sheet'), onTap: () async {
            final r = await nav.sheet<String>(const _Sheet());
            app.lastResult.value = 'sheet $r';
          }),
          Btn('Snack', key: const ValueKey('show-snack'), onTap: () {
            app.counter.add(10);
            nav.snack(
              Snack(
                const Text('Added 10', key: ValueKey('snack-text')),
                duration: const Duration(seconds: 3),
                action: SnackAction(label: 'Undo', onPressed: app.counter.undo),
              ),
            );
          }),
        ]),
        row([
          for (final name in app.fx.keys)
            Btn(name, key: ValueKey('fx-$name'), onTap: () => nav.push<void>(app.fx[name]!)),
        ]),
      ],
    );
  }
}

class _NoteAdder extends StatefulWidget {
  const _NoteAdder(this.app);
  final KitchenApp app;

  @override
  State<_NoteAdder> createState() => _NoteAdderState();
}

class _NoteAdderState extends State<_NoteAdder> {
  String _text = '';
  int _gen = 0;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: PlainField(
          key: ValueKey('note-field-$_gen'),
          onChanged: (s) => _text = s,
        ),
      ),
      Btn('Add', key: const ValueKey('add-note'), onTap: () {
        if (_text.trim().isEmpty) return;
        widget.app.notes.add(_text.trim());
        setState(() {
          _text = '';
          _gen++;
        });
      }),
    ],
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12)),
        child: DefaultTextStyle(style: TextStyle(color: p.text, fontSize: 15), child: child),
      ),
    );
  }
}

class _AskDialog extends StatelessWidget {
  const _AskDialog();

  @override
  Widget build(BuildContext context) => _Box(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Are you sure?', key: ValueKey('dialog-text')),
        row([
          Btn('Yes', key: const ValueKey('dialog-yes'), onTap: () => context.nav.back(true)),
          Btn('No', key: const ValueKey('dialog-no'), onTap: () => context.nav.back(false)),
        ]),
      ],
    ),
  );
}

class _Sheet extends StatelessWidget {
  const _Sheet();

  @override
  Widget build(BuildContext context) {
    final p = PaletteScope.of(context);
    return Container(
      color: p.surface,
      padding: const EdgeInsets.all(16),
      child: DefaultTextStyle(
        style: TextStyle(color: p.text, fontSize: 15),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('A sheet', key: ValueKey('sheet-text')),
            Btn('OK', key: const ValueKey('sheet-ok'), onTap: () => context.nav.back('ok')),
          ],
        ),
      ),
    );
  }
}

/// A store that lives as long as one detail screen (screen stores).
/// A screen store: one per detail screen shown, gone when it leaves.
final class DetailStore extends Store<int> {
  DetailStore() : super(0);
  void bump() => set(state + 1);
}

class DetailScreen extends StatelessWidget {
  const DetailScreen(this.app, this.id, {super.key});
  final KitchenApp app;
  final int id;

  @override
  Widget build(BuildContext context) {
    final store = context.of<DetailStore>();
    return KsPage(
      title: 'Item $id',
      children: [
        Text('Item $id', key: const ValueKey('detail-title')),
        Watch((_) => Text('Taps ${store.state}', key: const ValueKey('detail-count'))),
        row([
          Btn('Tap', key: const ValueKey('detail-inc'), onTap: store.bump),
          Btn('Next', key: const ValueKey('detail-next'), onTap: () => app.nav.push<void>(app.detail(id + 1))),
          Btn('Done', key: const ValueKey('detail-done'), onTap: () => app.nav.back('done-$id')),
          Btn('Delete', key: const ValueKey('detail-delete'), onTap: () async {
            final yes = await app.nav.push<bool>(app.confirm(id));
            if (yes ?? false) unawaited(app.nav.back('deleted-$id'));
          }),
          Btn('Back', key: const ValueKey('detail-back'), onTap: () => app.nav.back()),
        ]),
      ],
    );
  }
}

class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog(this.app, this.id, {super.key});
  final KitchenApp app;
  final int id;

  @override
  Widget build(BuildContext context) => _Box(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Delete item $id?', key: const ValueKey('confirm-text')),
        row([
          Btn('Delete', key: const ValueKey('confirm-yes'), onTap: () => app.nav.back(true)),
          Btn('Keep', key: const ValueKey('confirm-no'), onTap: () => app.nav.back(false)),
        ]),
      ],
    ),
  );
}

class SimpleScreen extends StatelessWidget {
  const SimpleScreen(this.app, this.title, this.pageKey, {super.key});
  final KitchenApp app;
  final String title;
  final String pageKey;

  @override
  Widget build(BuildContext context) => KsPage(
    key: ValueKey(pageKey),
    title: title,
    children: [Btn('Back', key: const ValueKey('simple-back'), onTap: () => app.nav.back())],
  );
}

class FormsScreen extends StatelessWidget {
  const FormsScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) => Scope(
    create: [Draft.new],
    child: Builder(
      builder: (context) => RestoreStores(
        restorationId: 'forms',
        stores: (context) => [context.of<Draft>()],
        child: Builder(
          builder: (context) {
            final draft = context.of<Draft>();
            return KsPage(
              title: 'Forms',
              children: [
                const Text('Draft (kept through a system restore)'),
                PlainField(
                  key: const ValueKey('draft-field'),
                  initial: draft.peek,
                  onChanged: draft.edit,
                ),
                Watch((_) => Text('Draft: ${draft.state}', key: const ValueKey('draft-value'))),
                Btn('Sign up', key: const ValueKey('forms-signup'), onTap: () => app.nav.push<void>(app.signUp)),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class SignUpScreen extends StatelessWidget {
  const SignUpScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) {
    final f = context.of<SignUpForm>();
    return Watch(
      (_) => LeaveGuard(
        enabled: f.form.isDirty.state,
        check: (to) async => await app.nav.dialog<bool>(const _DiscardDialog()) ?? false,
        child: KsPage(
          title: 'Sign up',
          children: [
            CellField(f.name, key: const ValueKey('su-name'), hint: 'name'),
            CellField(f.email, key: const ValueKey('su-email'), hint: 'email'),
            CellField(f.password, key: const ValueKey('su-password'), hint: 'password', obscure: true),
            CellField(f.confirm, key: const ValueKey('su-confirm'), hint: 'confirm', obscure: true),
            Text(
              f.form.isSubmitting.state
                  ? 'Sending'
                  : (f.state ?? (f.form.isValid.state ? 'Ready' : 'Incomplete')),
              key: const ValueKey('su-status'),
            ),
            Text('Errors ${f.form.errors.state.length}', key: const ValueKey('su-errors')),
            row([
              Btn('Create account', key: const ValueKey('su-submit'), onTap: () => unawaited(f.submit())),
              Btn('Back', key: const ValueKey('su-back'), onTap: () => app.nav.back()),
            ]),
          ],
        ),
      ),
    );
  }
}

class _DiscardDialog extends StatelessWidget {
  const _DiscardDialog();

  @override
  Widget build(BuildContext context) => _Box(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Discard changes?', key: ValueKey('discard-text')),
        row([
          Btn('Discard', key: const ValueKey('discard-yes'), onTap: () => context.nav.back(true)),
          Btn('Stay', key: const ValueKey('discard-no'), onTap: () => context.nav.back(false)),
        ]),
      ],
    ),
  );
}

class DataScreen extends StatelessWidget {
  const DataScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) => KsPage(
    title: 'Data',
    children: [
      row([
        Btn('Load', key: const ValueKey('items-load'), onTap: () => unawaited(app.items.refresh())),
        Btn('Fail next', key: const ValueKey('items-fail-next'), onTap: () => app.items.failNext.value = true),
        Btn('Flaky', key: const ValueKey('flaky'), onTap: () => unawaited(app.callFlaky('k${DateTime.now().microsecondsSinceEpoch}'))),
        Btn('Big list', key: const ValueKey('open-big'), onTap: () => app.nav.go(app.bigList)),
        Btn('Paged', key: const ValueKey('open-paged'), onTap: () => app.nav.go(app.pagedList)),
      ]),
      Watch((_) => Text('Flaky: ${app.flaky.state}', key: const ValueKey('flaky-result'))),
      Watch((_) {
        final s = app.items.state;
        return switch (s) {
          AsyncLoading(previousData: null) => const Text('Loading items', key: ValueKey('items-loading')),
          AsyncError(:final error) => Column(
            key: const ValueKey('items-error'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_describe(error), key: const ValueKey('items-error-text')),
              Btn('Retry', key: const ValueKey('items-retry'), onTap: () => unawaited(app.items.refresh())),
            ],
          ),
          _ => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${s.data?.length ?? 0} items', key: const ValueKey('items-count')),
              for (final item in (s.data ?? const <Item>[]).take(5))
                Text(item.title, key: ValueKey('item-${item.id}')),
            ],
          ),
        };
      }),
    ],
  );
}

String _describe(Object e) => switch (e) {
  NetHttpError(:final status) => 'Server error $status',
  NetOffline() => 'Offline',
  NetTimeout() => 'Timed out',
  _ => 'Error ${e.runtimeType}',
};

class BigListScreen extends StatelessWidget {
  const BigListScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) => KsPage(
    title: 'Big list',
    scroll: false,
    children: [
      Watch(
        (_) => row([
          Text('Selected ${app.selected.length}', key: const ValueKey('sel-count')),
          Btn('Undo selection', key: const ValueKey('sel-undo'), onTap: app.selected.canUndo ? app.selected.undo : null),
          Btn('Back', key: const ValueKey('big-back'), onTap: () => app.nav.back()),
        ]),
      ),
      Expanded(
        child: Watch(
          (_) => ListView.builder(
            key: const ValueKey('big-list'),
            itemCount: app.big.length,
            itemExtent: 44,
            itemBuilder: (context, i) => GestureDetector(
              key: ValueKey('row-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => app.selected.contains(i) ? app.selected.remove(i) : app.selected.add(i),
              child: Watch(
                (_) => Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  color: app.selected.contains(i)
                      ? PaletteScope.of(context).accent.withValues(alpha: 0.3)
                      : null,
                  child: Text('Row ${app.big[i]}'),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class PagedScreen extends StatelessWidget {
  const PagedScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) => KsPage(
    title: 'Paged',
    scroll: false,
    children: [
      Watch(
        (_) => Text(
          '${app.paged.items.length} loaded, more: ${app.paged.hasMore}',
          key: const ValueKey('paged-count'),
        ),
      ),
      Expanded(
        child: Watch(
          (_) => ListView.builder(
            key: const ValueKey('paged-list'),
            itemCount: app.paged.items.length + (app.paged.hasMore ? 1 : 0),
            itemExtent: 40,
            itemBuilder: (context, i) {
              app.paged.loadMoreNear(i);
              if (i == app.paged.items.length) {
                return const Text('Loading more', key: ValueKey('paged-more'));
              }
              return Text('N ${app.paged.items[i]}', key: ValueKey('p-$i'));
            },
          ),
        ),
      ),
    ],
  );
}

class LiveScreen extends StatelessWidget {
  const LiveScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  Widget build(BuildContext context) {
    var text = '';
    return KsPage(
      title: 'Live',
      children: [
        Btn('Connect', key: const ValueKey('live-connect'), onTap: () => app.live.socket),
        Watch(
          (_) => Text(
            'Socket ${app.live.stateName}',
            key: const ValueKey('socket-state'),
          ),
        ),
        PlainField(key: const ValueKey('live-field'), onChanged: (s) => text = s),
        row([
          Btn('Send', key: const ValueKey('live-send'), onTap: () => app.live.send(text)),
          Btn('Kick', key: const ValueKey('live-kick'), onTap: () => unawaited(app.live.kick())),
        ]),
        Watch(
          (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${app.live.state.length} messages', key: const ValueKey('msg-count')),
              for (final (i, m) in app.live.state.indexed) Text(m, key: ValueKey('msg-$i')),
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.app, {super.key});
  final KitchenApp app;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  ({String data, String cache})? _dirs;
  Object? _dirsError;

  @override
  void initState() {
    super.initState();
    folders().then(
      (d) => mounted ? setState(() => _dirs = d) : null,
      onError: (Object e) => mounted ? setState(() => _dirsError = e) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return KsPage(
      title: 'Settings',
      children: [
        Watch(
          (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('greeting', {'name': 'Asha'}), key: const ValueKey('greeting')),
              Text(t.plural('items', 3), key: const ValueKey('plural-3')),
              Text(t.plural('items', 1), key: const ValueKey('plural-1')),
              Text('Locale ${Lucia.locale.state}', key: const ValueKey('locale')),
            ],
          ),
        ),
        row([
          for (final l in ['en', 'hi', 'pt_BR'])
            Btn(l, key: ValueKey('lang-$l'), onTap: () => app.setLocale(l)),
        ]),
        Watch(
          (_) => Text(
            'Theme ${app.isDark(context) ? 'dark' : 'light'}'
            '${app.prefs.state.followSystem ? ' (system)' : ''}',
            key: const ValueKey('theme-name'),
          ),
        ),
        row([
          Btn('Dark', key: const ValueKey('dark-on'), onTap: () => app.prefs.setDark(true)),
          Btn('Light', key: const ValueKey('dark-off'), onTap: () => app.prefs.setDark(false)),
          Btn('System', key: const ValueKey('dark-system'), onTap: app.prefs.followSystem),
        ]),
        Text('Data folder: ${_dirs?.data ?? _dirsError ?? '...'}', key: const ValueKey('data-dir')),
        Text('Cache folder: ${_dirs?.cache ?? _dirsError ?? '...'}', key: const ValueKey('cache-dir')),
        const Text('Storage: ${isWeb ? 'IndexedDB' : 'file'} under CipherStorage', key: const ValueKey('storage-kind')),
        row([
          Btn('Save secret', key: const ValueKey('secret-save'), onTap: () => app.secret.value = 'top-secret-value'),
          Btn('Clear all saved', key: const ValueKey('clear-all'), danger: true, onTap: () => unawaited(Lucia.clearPersisted())),
        ]),
        Watch((_) => Text('Secret ${app.secret.state.isEmpty ? 'none' : 'set'}', key: const ValueKey('secret-state'))),
      ],
    );
  }
}

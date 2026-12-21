import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_router/lucia_router.dart';

import 'cipher.dart';
import 'platform.dart';
import 'screens.dart';
import 'stores.dart';
import 'ui.dart';

/// Where the test server is: `--dart-define=KS_API=http://10.0.2.2:18123`.
const apiBase = String.fromEnvironment('KS_API', defaultValue: 'http://127.0.0.1:18123');

/// The key the test-only cipher uses.
const cipherKey = 'kitchen-sink-key-1';

/// Texts in three languages (Lucia `Translations`).
final t = Translations({
  'en': {
    'greeting': 'Hello {name}',
    'items.one': '{n} item',
    'items.other': '{n} items',
    'tab.home': 'Home',
    'tab.forms': 'Forms',
    'tab.data': 'Data',
    'tab.live': 'Live',
    'tab.settings': 'Settings',
  },
  'hi': {
    'greeting': 'नमस्ते {name}',
    'items.one': '{n} चीज़',
    'items.other': '{n} चीज़ें',
    'tab.home': 'होम',
    'tab.settings': 'सेटिंग्स',
  },
  'pt': {
    'greeting': 'Olá {name}',
    'items.one': '{n} item',
    'items.other': '{n} itens',
    'tab.home': 'Início',
  },
  'pt_BR': {'tab.settings': 'Ajustes'},
});

/// One running kitchen sink: storage, network, stores, router.
final class KitchenApp {
  KitchenApp({String api = apiBase}) {
    net = Net(
      baseUrl: api,
      timeout: const Duration(seconds: 8),
      retry: const RetryPolicy(times: 3, delay: Duration(milliseconds: 150)),
    );
    opens.value = opens.peek + 1;
    Lucia.locale.value = locale.peek;
    nav = _nav();
  }

  /// Opens the app's storage: the platform storage under [CipherStorage].
  /// [fromDisk] reopens it from the file / database (a restart).
  static Future<void> setUpStorage({bool fromDisk = false}) async {
    final inner = fromDisk ? await reopenFromDisk() : await openBaseStorage();
    Lucia.storage = CipherStorage(inner: inner, cipher: TestOnlyCipher(cipherKey));
  }

  /// The storage under the cipher, to check what is really written.
  static LuciaStorage? get innerStorage => switch (Lucia.storage) {
    final CipherStorage c => c.inner,
    _ => null,
  };

  late final Net net;
  final counter = Counter();
  final prefs = Prefs();
  final notes = ListCell<String>.persisted('ks.notes', undo: true);
  final opens = PersistedCell<int>('ks.opens', 0);
  final locale = PersistedCell<String>('ks.locale', 'en');
  final secret = PersistedCell<String>('ks.secret', '');
  final marker = PersistedCell<String>('ks.marker', '');
  final unlocked = false.cell;
  final lastResult = Cell<String?>(null);
  final sharedLog = Cell<String?>(null);
  late final items = Items(net);
  late final live = Live(net);
  late final big = ListCell<int>([for (var i = 0; i < 10000; i++) i]);
  late final selected = SetCell<int>.undoable();
  late final paged = PagedCell<int, int>(
    (cursor) => net.get(
      '/page',
      query: {'cursor': cursor},
      as: (json) => PageResult<int, int>(
        [for (final n in json['items']! as List) n as int],
        next: json['next'] as int?,
      ),
    ),
    first: 0,
  );
  final flaky = Cell<String>('');
  late final Nav nav;

  void setLocale(String tag) {
    locale.value = tag;
    Lucia.locale.value = tag;
  }

  Future<void> callFlaky(String key) async {
    flaky.value = 'calling';
    try {
      final r = await net.get(
        '/flaky',
        query: {'key': key, 'fails': 2},
        as: (json) => json['attempts']! as int,
      );
      flaky.value = 'ok after $r';
    } on NetError catch (e) {
      flaky.value = 'failed: ${e.runtimeType}';
    }
  }

  // Screens.
  late final homeTab = Screen('/home', () => HomeScreen(this), children: [detail]);
  late final detail = Screen1<int>(
    'items/:id',
    (id) => DetailScreen(this, id),
    stores: [DetailStore.new],
    children: [confirm],
  );
  late final confirm = Screen1<int>(
    'confirm',
    (id) => ConfirmDialog(this, id),
    kind: ScreenKind.dialog,
  );
  late final formsTab = Screen('/forms', () => FormsScreen(this));
  late final dataTab = Screen('/data', () => DataScreen(this), children: [bigList, pagedList]);
  late final bigList = Screen('big', () => BigListScreen(this));
  late final pagedList = Screen('paged', () => PagedScreen(this));
  late final liveTab = Screen('/live', () => LiveScreen(this));
  late final settingsTab = Screen('/settings', () => SettingsScreen(this));
  late final about = Screen(
    '/about',
    () => SimpleScreen(this, 'About', 'about-page'),
    transition: ScreenTransition.slideUp,
  );
  late final secretScreen = Screen(
    '/secret',
    () => SimpleScreen(this, 'Secret', 'secret-page'),
    guard: (to) => unlocked.state ? null : homeTab,
  );
  late final signUp = Screen(
    '/signup',
    () => SignUpScreen(this),
    stores: [() => SignUpForm(net)],
    transition: ScreenTransition.slide,
  );
  late final fx = {
    for (final (name, tr) in [
      ('fade', ScreenTransition.fade),
      ('slide', ScreenTransition.slide),
      ('scale', ScreenTransition.scale),
      ('zoom', ScreenTransition.zoom),
      ('size', ScreenTransition.size),
      ('reveal', ScreenTransition.circularReveal),
      ('none', ScreenTransition.none),
      ('platform', ScreenTransition.platform),
    ])
      name: Screen('/fx/$name', () => SimpleScreen(this, 'FX $name', 'fx-$name-page'), transition: tr),
  };

  Nav _nav() => Nav(
    initial: '/home',
    screens: [
      Tabs(
        tabs: [homeTab, formsTab, dataTab, liveTab, settingsTab],
        builder: (context, tabs) => Frame(app: this, tabs: tabs),
      ),
      about,
      secretScreen,
      signUp,
      ...fx.values,
    ],
  );

  /// Whether the app is dark now.
  bool isDark(BuildContext context) => prefs.state.followSystem
      ? MediaQuery.platformBrightnessOf(context) == Brightness.dark
      : prefs.state.dark;

  /// The app widget: router, palette, log overlay.
  Widget widget() => Watch(
    (_) => WidgetsApp.router(
      title: 'Lucia kitchen sink',
      color: const Color(0xFF2F7D6D),
      routerConfig: nav,
      restorationScopeId: 'ks',
      locale: Lucia.locale.state.toLocale(),
      supportedLocales: const [Locale('en'), Locale('hi'), Locale('pt'), Locale('pt', 'BR')],
      textStyle: const TextStyle(fontSize: 15),
      builder: (context, child) => Watch((context) {
        final palette = isDark(context) ? Palette.night : Palette.light;
        return PaletteScope(
          palette: palette,
          child: LuciaLogOverlay(
            enabled: true,
            // Top corner: the bottom one would sit on the Settings tab.
            alignment: AlignmentDirectional.topEnd,
            onShare: (text) => sharedLog.value = text,
            child: ColoredBox(
              key: const ValueKey('app-background'),
              color: palette.background,
              child: child!,
            ),
          ),
        );
      }),
    ),
  );

  void dispose() {
    nav.dispose();
    live.dispose();
    items.dispose();
    paged.dispose();
    net.close();
  }
}

/// Starts the real app (main) and returns it.
Future<KitchenApp> start() async {
  WidgetsFlutterBinding.ensureInitialized();
  await KitchenApp.setUpStorage();
  return KitchenApp();
}

/// Ignore a future on purpose.
void fireAndForget(Future<void> f) => unawaited(f);

// FR-03 method names from the stack traces of every compiler: the Dart VM,
// dartdevc (debug web), dart2js and dart2wasm. The traces are recorded from
// real runs (Chrome 2026-12, Flutter 3.50); they are parsed here on any
// platform. The live check in the browser is store_test.dart and friends
// under `flutter test --platform chrome [--wasm]`.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show debugCallerName;

class Counter extends Store<int> {
  Counter() : super(0);
  void plus() => set(state + 1);
}

class Users extends AsyncStore<String> {}

const _ddc = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 67:30                                          _callerName
package:lucia/src/core/store.dart 460:26                                          [_methodName]
package:lucia/src/core/store.dart 421:13                                          [_report]
package:lucia/src/core/store.dart 379:21                                          [_setSlow]
package:lucia/src/core/store.dart 350:7                                           [_set]
package:lucia/src/core/store.dart 126:24                                          set
counter.dart 5:62                                                                 %MEMBER%
main.dart 9:65                                                                    <fn>
package:test_api/src/backend/declarer.dart 253:25                                 <fn>
''';

const _ddcAsyncStart = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 67:30                                          _callerName
package:lucia/src/core/store.dart 475:57                                          [_nameNow]
package:lucia/src/core/async.dart 168:18                                          <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
package:stack_trace/src/stack_zone_specification.dart 138:43                      <fn>
package:stack_trace/src/stack_zone_specification.dart 207:15                      [_run]
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:3                _asyncStartSync
package:lucia/src/core/async.dart 165:16                                          load
support.dart 113:29                                                               refresh
main.dart 4:108                                                                   <fn>
''';

const _ddcResumed = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 67:30                                          _callerName
package:lucia/src/core/store.dart 460:26                                          [_methodName]
package:lucia/src/core/store.dart 350:7                                           [_set]
package:lucia/src/core/store.dart 126:24                                          set
support.dart 39:5                                                                 <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/async/zone.dart 843:24                                               [_runUnaryZoned]
''';

const _wasm = '''
    at M._callerName (http://localhost:59075/main.dart.wasm:wasm-function[8037]:0xc81c0)
    at M._StoreCore._methodName (http://localhost:59075/main.dart.wasm:wasm-function[7992]:0xc7890)
    at M._StoreCore._report closure at file:///app/lucia/lib/src/core/store.dart:418:20 (http://localhost:59075/main.dart.wasm:wasm-function[7736]:0xb8bb3)
    at M.closure wrapper at file:///app/lucia/lib/src/core/store.dart:418:20 trampoline (http://localhost:59075/main.dart.wasm:wasm-function[7681]:0xb803a)
    at M._guardObserver (http://localhost:59075/main.dart.wasm:wasm-function[7682]:0xb808b)
    at M._StoreCore._report (http://localhost:59075/main.dart.wasm:wasm-function[7671]:0xb7f40)
    at M._MixinApplication45&Store&ListMixin&_InPlace._changed (http://localhost:59075/main.dart.wasm:wasm-function[8643]:0xd19fb)
    at M.ListCell.add (body) (http://localhost:59075/main.dart.wasm:wasm-function[8639]:0xd1897)
    at M.ListCell.add (unchecked entry) (http://localhost:59075/main.dart.wasm:wasm-function[8638]:0xd1871)
    at M.%MEMBER% (http://localhost:59075/main.dart.wasm:wasm-function[9586]:0xe12d3)
    at M.main closure at org-dartlang-app:///main.dart:132:65 (http://localhost:59075/main.dart.wasm:wasm-function[9585]:0xe12a4)
''';

const _wasmResumed = '''
    at M._callerName (http://localhost:59075/main.dart.wasm:wasm-function[8037]:0xc81c0)
    at M._StoreCore._methodName (http://localhost:59075/main.dart.wasm:wasm-function[7992]:0xc7890)
    at M._StoreCore._set (http://localhost:59075/main.dart.wasm:wasm-function[7643]:0xb78ea)
    at M.AsyncStore.load inner (http://localhost:59075/main.dart.wasm:wasm-function[7628]:0xb608d)
    at M._awaitHelper closure at org-dartlang-sdk:///dart-sdk/lib/_internal/wasm/common/async_patch.dart:95:5 (http://localhost:59075/main.dart.wasm:wasm-function[5011]:0x8d04d)
    at M.StackZoneSpecification._run (http://localhost:59075/main.dart.wasm:wasm-function[746]:0x4a880)
''';

const _dart2js = '''
Error
    at Object.StackTrace_current (http://localhost/main.dart.js:2203:38)
    at Object._callerName (http://localhost/main.dart.js:4011:20)
    at Counter._methodName\$2 (http://localhost/main.dart.js:4102:16)
    at Counter._report\$3 (http://localhost/main.dart.js:4123:16)
    at Counter._setSlow\$2 (http://localhost/main.dart.js:4140:12)
    at Counter._set\$2 (http://localhost/main.dart.js:4155:12)
    at Counter.\$set\$1 (http://localhost/main.dart.js:4160:12)
    at Counter.%MEMBER% (http://localhost/main.dart.js:5012:12)
    at http://localhost/main.dart.js:5959:18
    at _wrapJsFunctionForAsync_closure.\$protected (http://localhost/main.dart.js:3001:15)
''';

const _dart2jsAsyncStart = '''
Error
    at Object.StackTrace_current (http://localhost/main.dart.js:2203:38)
    at Object._callerName (http://localhost/main.dart.js:4011:20)
    at http://localhost/main.dart.js:7306:79
    at _wrapJsFunctionForAsync_closure.\$protected (http://localhost/main.dart.js:3001:15)
    at _wrapJsFunctionForAsync_closure.call\$2 (http://localhost/main.dart.js:3010:12)
    at Object._asyncStartSync (http://localhost/main.dart.js:2990:20)
    at Users.load\$body\$AsyncStore (http://localhost/main.dart.js:7330:14)
    at Users.load\$1 (http://localhost/main.dart.js:7340:19)
    at Users.refresh\$0 (http://localhost/main.dart.js:8100:19)
    at http://localhost/main.dart.js:4529:47
''';

const _dart2jsResumed = '''
Error
    at Object.StackTrace_current (http://localhost/main.dart.js:2203:38)
    at Object._callerName (http://localhost/main.dart.js:4011:20)
    at Counter._methodName\$2 (http://localhost/main.dart.js:4102:16)
    at Counter._set\$2 (http://localhost/main.dart.js:4155:12)
    at Counter.\$set\$1 (http://localhost/main.dart.js:4160:12)
    at http://localhost/main.dart.js:11624:27
    at _wrapJsFunctionForAsync_closure.\$protected (http://localhost/main.dart.js:3001:15)
    at _wrapJsFunctionForAsync_closure.call\$2 (http://localhost/main.dart.js:3010:12)
    at _awaitOnObject_closure.call\$1 (http://localhost/main.dart.js:3020:12)
    at _RootZone.runUnary\$2\$2 (http://localhost/main.dart.js:3500:12)
''';

const _dart2jsMinified = '''
Error
    at Object.r (http://localhost/main.dart.js:968:17)
    at Object.a2 (http://localhost/main.dart.js:1201:17)
    at W.b4 (http://localhost/main.dart.js:1257:14)
    at W.F (http://localhost/main.dart.js:1260:14)
    at cA (http://localhost/main.dart.js:1057:26)
''';

const _vm = '''
#0      _callerName (package:lucia/src/core/naming.dart:131:5)
#1      _StoreCore._methodName (package:lucia/src/core/store.dart:460:12)
#2      _StoreCore._report (package:lucia/src/core/store.dart:421:13)
#3      _StoreCore._set (package:lucia/src/core/store.dart:350:7)
#4      _StoreCore.set (package:lucia/src/core/store.dart:126:24)
#5      %MEMBER% (package:app/counter.dart:5:62)
#6      main.<anonymous closure> (file:///app/test/counter_test.dart:9:65)
''';

String _with(String trace, String member) =>
    trace.replaceFirst('%MEMBER%', member);

void main() {
  group('FR-03 method names from every compiler', () {
    test('Dart VM', () {
      expect(debugCallerName(_with(_vm, 'Counter.plus')), 'plus');
      expect(debugCallerName(_with(_vm, 'Counter.value=')), 'value=');
      expect(
        debugCallerName(_with(_vm, 'Counter.plus.<anonymous closure>')),
        'plus',
      );
      expect(debugCallerName(_with(_vm, 'new Counter')), '<init>');
      expect(debugCallerName(_with(_vm, 'topLevel')), isNull);
    });

    test('dartdevc (debug web): members without a class', () {
      expect(debugCallerName(_with(_ddc, 'plus')), 'plus');
      expect(debugCallerName(_with(_ddc, 'get total')), 'total');
      expect(debugCallerName(_with(_ddc, 'set value')), 'value=');
      expect(debugCallerName(_with(_ddc, '[_load]')), '_load');
      expect(debugCallerName(_with(_ddc, '<fn>')), isNull);
      expect(debugCallerName(_with(_ddc, 'new')), '<init>');
    });

    test('dartdevc: the sync start of an async Lucia call skips the zone '
        'frames of package:stack_trace', () {
      expect(debugCallerName(_ddcAsyncStart, Users()), 'refresh');
    });

    test('dartdevc: an async body resumed after an await has no name', () {
      expect(debugCallerName(_ddcResumed, Counter()), isNull);
    });

    test('dart2wasm: declaring classes, closures, wrappers, mixin '
        'applications', () {
      expect(debugCallerName(_with(_wasm, 'Todos.addItem')), 'addItem');
      expect(debugCallerName(_with(_wasm, 'Todos.addItem inner')), 'addItem');
      expect(debugCallerName(_with(_wasm, 'topLevel')), isNull);
      expect(
        debugCallerName(_with(_wasm, 'Todos.addItem closure at x.dart:1:1')),
        'addItem',
      );
    });

    test('dart2wasm: an async Lucia body resumed after an await is not '
        'followed into the event loop', () {
      expect(debugCallerName(_wasmResumed, Users()), isNull);
    });

    test(r'dart2js: receiver-named frames, $N suffixes, escapes, setters, '
        'constructor bodies', () {
      final store = Counter();
      String? name(String member) =>
          debugCallerName(_with(_dart2js, member), store);
      expect(name(r'plus$0'), 'plus');
      expect(name(r'add$2$at'), 'add');
      expect(name(r'set$value'), 'value=');
      expect(name(r'get$total'), 'total');
      expect(name(r'$call$1'), 'call');
      expect(name(r'Counter$named$0'), '<init>');
    });

    test('dart2js: a plain store\'s own method named like an AsyncStore '
        'member is the caller', () {
      expect(debugCallerName(_with(_dart2js, r'load$0'), Counter()), 'load');
    });

    test('dart2js: closures, statics and top-level functions', () {
      String? frame(String member) => debugCallerName(
        _dart2js.replaceFirst('at Counter.%MEMBER%', 'at $member'),
        Counter(),
      );
      expect(frame(r'Todos_addItem_closure.call$0'), 'addItem');
      expect(frame(r'main_closure.call$0'), isNull);
      expect(frame(r'Object.Todos_create'), 'create');
      expect(frame(r'Object.topLevel'), isNull);
      expect(frame(r'Object.Lucia_action'), isNull); // Lucia's own: skipped
    });

    test('dart2js: the sync start of an async Lucia call reaches the store '
        'method', () {
      expect(debugCallerName(_dart2jsAsyncStart, Users()), 'refresh');
    });

    test('dart2js: an async body resumed after an await has no name', () {
      expect(debugCallerName(_dart2jsResumed, Counter()), isNull);
    });

    test('minified release builds: no names, never a minified one', () {
      expect(debugCallerName(_dart2jsMinified, Counter()), isNull);
    });
  });

  test('FR-75 without a method name, the strict-action message asks for '
      "action('name', ...)", () {
    // A build without names (minified web, obfuscated) reads `<unknown>`
    // like names switched off read `<off>`: neither can be put in the hint.
    Lucia.captureMethodNames = false;
    Lucia.actionRule = ActionRule.required;
    addTearDown(() {
      Lucia.actionRule = ActionRule.optional;
      Lucia.captureMethodNames = true;
    });
    expect(
      Counter().plus,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(
            contains(
              'Counter changed state. Lucia.actionRule requires changes inside a named action',
            ),
            contains("action('name', () => ...)"),
            isNot(contains('<off>')),
          ),
        ),
      ),
    );
  });
}

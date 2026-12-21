// FR-03 method names from real Firefox (and one Chrome) traces.
//
// Recorded, not written by hand: Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:162.0) Gecko/20100101 Firefox/162.0
// on macOS, Dart 3.14 / Flutter 3.50.1, 2026-12-19. A small app changed a
// store from four kinds of caller (below) through a copy of Lucia whose
// `_callerName` also kept each trace it read, and posted them back. Builds:
// `flutter run -d web-server` (dartdevc, source-mapped by Flutter), `dart
// compile js -O1` (dart2js, names kept) and `dart compile wasm -O1
// --no-strip-wasm`. `_chromeDdcAsyncStart` is the same dartdevc app in
// Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/159.0.0.0 Safari/537.36. Traces are cut after the frames that matter.
//
// `_ffJsMainBody` is assembled from two real Firefox traces of the same
// build: Lucia's own frames, then the frames below a change made inside
// `plus()` after dart2js inlined it into `main`'s async body.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show debugCallerName;

// The recording app's store (method bodies as recorded).
class Counter extends Store<int> {
  Counter() : super(0);
  void plus() => set(state + 1);
  void bump(int by) {
    for (var i = 0; i < by; i++) {
      if (i.isOdd) continue;
    }
    set(state + by);
  }

  Future<void> early() async {
    set(state + 100);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> late() async {
    await Future<void>.delayed(Duration.zero);
    set(state + 1000);
  }
}

const _ffDdcPlus = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 239:24                                         _callerName
package:lucia/src/core/store.dart 560:12                                          [_methodName]
package:lucia/src/core/store.dart 493:11                                          [_report]
package:lucia/src/core/store.dart 443:7                                           [_setSlow]
package:lucia/src/core/store.dart 413:7                                           [_set]
package:lucia/src/core/store.dart 156:24                                          set
package:ffddc/main.dart 19:18                                                     plus
package:ffddc/main.dart 58:4                                                      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15               _asyncStartSync
package:ffddc/main.dart 47:14                                                     main\$
dart-sdk/lib/_internal/js_dev_runtime/private/ddc_runtime/operations.dart 118:77  tear
web_entrypoint.dart 24:31                                                         <fn>
lib/ui_web/ui_web/initialization.dart 39:15                                       <fn>
''';
const _ffDdcMethod = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 239:24                                         _callerName
package:lucia/src/core/store.dart 560:12                                          [_methodName]
package:lucia/src/core/store.dart 493:11                                          [_report]
package:lucia/src/core/store.dart 443:7                                           [_setSlow]
package:lucia/src/core/store.dart 413:7                                           [_set]
package:lucia/src/core/store.dart 156:24                                          set
package:ffddc/main.dart 25:5                                                      bump
package:ffddc/main.dart 60:4                                                      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15               _asyncStartSync
package:ffddc/main.dart 47:14                                                     main\$
dart-sdk/lib/_internal/js_dev_runtime/private/ddc_runtime/operations.dart 118:77  tear
web_entrypoint.dart 24:31                                                         <fn>
lib/ui_web/ui_web/initialization.dart 39:15                                       <fn>
''';
const _ffDdcAsyncStart = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 239:24                                         _callerName
package:lucia/src/core/store.dart 560:12                                          [_methodName]
package:lucia/src/core/store.dart 493:11                                          [_report]
package:lucia/src/core/store.dart 443:7                                           [_setSlow]
package:lucia/src/core/store.dart 413:7                                           [_set]
package:lucia/src/core/store.dart 156:24                                          set
package:ffddc/main.dart 30:5                                                      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15               _asyncStartSync
package:ffddc/main.dart 29:16                                                     early
package:ffddc/main.dart 62:10                                                     <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15               _asyncStartSync
''';
const _ffDdcAsyncResumed = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28       get current
package:lucia/src/core/naming.dart 239:24                                _callerName
package:lucia/src/core/store.dart 560:12                                 [_methodName]
package:lucia/src/core/store.dart 493:11                                 [_report]
package:lucia/src/core/store.dart 443:7                                  [_setSlow]
package:lucia/src/core/store.dart 413:7                                  [_set]
package:lucia/src/core/store.dart 156:24                                 set
package:ffddc/main.dart 37:5                                             <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 589:19      <fn>
dart-sdk/lib/async/zone.dart 843:24                                      [_runUnaryZoned]
dart-sdk/lib/async/future_impl.dart 222:18                               handleValue
dart-sdk/lib/async/future_impl.dart 961:44                               handleValueCallback
dart-sdk/lib/async/future_impl.dart 990:13                               _propagateToListeners
dart-sdk/lib/async/future_impl.dart 723:7                                [_complete]
''';
const _chromeDdcAsyncStart = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28                get current
package:lucia/src/core/naming.dart 239:24                                         _callerName
package:lucia/src/core/store.dart 560:12                                          [_methodName]
package:lucia/src/core/store.dart 493:11                                          [_report]
package:lucia/src/core/store.dart 443:7                                           [_setSlow]
package:lucia/src/core/store.dart 413:7                                           [_set]
package:lucia/src/core/store.dart 156:24                                          set
package:ffddc/main.dart 30:5                                                      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:3                _asyncStartSync
package:ffddc/main.dart 29:16                                                     early
package:ffddc/main.dart 62:10                                                     <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23               <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:3                _asyncStartSync
''';
const _ffJsInlined = '''
StackTrace_current@http://127.0.0.1:8799/o1.js:3700:38
_callerName@http://127.0.0.1:8799/o1.js:4146:17
_methodName\$3@http://127.0.0.1:8799/o1.js:8096:14
_report\$4@http://127.0.0.1:8799/o1.js:8058:22
_setSlow\$3@http://127.0.0.1:8799/o1.js:8043:15
_set\$2@http://127.0.0.1:8799/o1.js:8003:15
main/\$async\$main<@http://127.0.0.1:8799/o1.js:4863:17
_wrapJsFunctionForAsync/\$protected@http://127.0.0.1:8799/o1.js:3129:19
call\$2@http://127.0.0.1:8799/o1.js:6231:12
_asyncStartSync@http://127.0.0.1:8799/o1.js:3093:20
main@http://127.0.0.1:8799/o1.js:4886:16
@http://127.0.0.1:8799/o1.js:8710:15
@http://127.0.0.1:8799/o1.js:8691:15
dartProgram@http://127.0.0.1:8799/o1.js:8704:5
@http://127.0.0.1:8799/o1.js:8713:3

''';
const _ffJsMethod = '''
StackTrace_current@http://127.0.0.1:8799/o1.js:3700:38
_callerName@http://127.0.0.1:8799/o1.js:4146:17
_methodName\$3@http://127.0.0.1:8799/o1.js:8096:14
_report\$4@http://127.0.0.1:8799/o1.js:8058:22
_setSlow\$3@http://127.0.0.1:8799/o1.js:8043:15
_set\$2@http://127.0.0.1:8799/o1.js:8003:15
bump\$1@http://127.0.0.1:8799/o1.js:8122:12
main/\$async\$main<@http://127.0.0.1:8799/o1.js:4865:17
_wrapJsFunctionForAsync/\$protected@http://127.0.0.1:8799/o1.js:3129:19
call\$2@http://127.0.0.1:8799/o1.js:6231:12
_asyncStartSync@http://127.0.0.1:8799/o1.js:3093:20
main@http://127.0.0.1:8799/o1.js:4886:16
@http://127.0.0.1:8799/o1.js:8710:15
@http://127.0.0.1:8799/o1.js:8691:15
dartProgram@http://127.0.0.1:8799/o1.js:8704:5
@http://127.0.0.1:8799/o1.js:8713:3
''';
const _ffJsAsyncStart = '''
StackTrace_current@http://127.0.0.1:8799/o1.js:3700:38
_callerName@http://127.0.0.1:8799/o1.js:4146:17
_methodName\$3@http://127.0.0.1:8799/o1.js:8096:14
_report\$4@http://127.0.0.1:8799/o1.js:8058:22
_setSlow\$3@http://127.0.0.1:8799/o1.js:8043:15
_set\$2@http://127.0.0.1:8799/o1.js:8003:15
early\$0/\$async\$early\$0<@http://127.0.0.1:8799/o1.js:8135:27
_wrapJsFunctionForAsync/\$protected@http://127.0.0.1:8799/o1.js:3129:19
call\$2@http://127.0.0.1:8799/o1.js:6231:12
_asyncStartSync@http://127.0.0.1:8799/o1.js:3093:20
early\$0@http://127.0.0.1:8799/o1.js:8144:16
main/\$async\$main<@http://127.0.0.1:8799/o1.js:4868:38
_wrapJsFunctionForAsync/\$protected@http://127.0.0.1:8799/o1.js:3129:19
call\$2@http://127.0.0.1:8799/o1.js:6231:12
_asyncStartSync@http://127.0.0.1:8799/o1.js:3093:20
main@http://127.0.0.1:8799/o1.js:4886:16
''';
const _ffJsAsyncResumed = '''
StackTrace_current@http://127.0.0.1:8799/o1.js:3700:38
_callerName@http://127.0.0.1:8799/o1.js:4146:17
_methodName\$3@http://127.0.0.1:8799/o1.js:8096:14
_report\$4@http://127.0.0.1:8799/o1.js:8058:22
_setSlow\$3@http://127.0.0.1:8799/o1.js:8043:15
_set\$2@http://127.0.0.1:8799/o1.js:8003:15
late\$0/\$async\$late\$0<@http://127.0.0.1:8799/o1.js:8161:27
_wrapJsFunctionForAsync/\$protected@http://127.0.0.1:8799/o1.js:3129:19
call\$2@http://127.0.0.1:8799/o1.js:6231:12
call\$1@http://127.0.0.1:8799/o1.js:6219:32
_runUnaryZoned\$2\$3@http://127.0.0.1:8799/o1.js:6686:25
call\$0@http://127.0.0.1:8799/o1.js:6561:38
_Future__propagateToListeners@http://127.0.0.1:8799/o1.js:3263:93
_complete\$1@http://127.0.0.1:8799/o1.js:6414:11
call\$0@http://127.0.0.1:8799/o1.js:6247:19
call\$0@http://127.0.0.1:8799/o1.js:6185:21
''';
const _ffWasmMethod = '''
@http://127.0.0.1:8799/w.wasm:wasm-function[451]:0x11146
@http://127.0.0.1:8799/w.wasm:wasm-function[426]:0x107a6
@http://127.0.0.1:8799/w.wasm:wasm-function[135]:0xab0f
@http://127.0.0.1:8799/w.wasm:wasm-function[74]:0x9a13
invokeMain@http://127.0.0.1:8799/w.mjs:258:37
@http://127.0.0.1:8799/w.html:1:190

''';
const _ffJsMainBody = '''
StackTrace_current@http://127.0.0.1:8799/o1.js:3700:38
_callerName@http://127.0.0.1:8799/o1.js:4146:17
_methodName\$3@http://127.0.0.1:8799/o1.js:8096:14
_report\$4@http://127.0.0.1:8799/o1.js:8058:22
_setSlow\$3@http://127.0.0.1:8799/o1.js:8043:15
_set\$2@http://127.0.0.1:8799/o1.js:8003:15
main\$body/\$async\$main<@http://127.0.0.1:8799/o1.js:5033:35
_wrapJsFunctionForAsync/\$protected@http://127.0.0.1:8799/o1.js:3168:19
call\$2@http://127.0.0.1:8799/o1.js:6550:12
_asyncStartSync@http://127.0.0.1:8799/o1.js:3132:20
main\$body@http://127.0.0.1:8799/o1.js:5076:16
''';

void main() {
  group('Firefox, dartdevc (debug builds)', () {
    test('methods are named', () {
      expect(debugCallerName(_ffDdcPlus, Counter()), 'plus');
      expect(debugCallerName(_ffDdcMethod, Counter()), 'bump');
    });
    test('an async method is named for a change before its first await', () {
      expect(debugCallerName(_ffDdcAsyncStart, Counter()), 'early');
      expect(debugCallerName(_chromeDdcAsyncStart, Counter()), 'early');
    });
    test('a change after an await has no name', () {
      expect(debugCallerName(_ffDdcAsyncResumed, Counter()), isNull);
    });
  });

  group('Firefox, dart2js', () {
    test('methods are named; an inlined one is not guessed', () {
      expect(debugCallerName(_ffJsMethod, Counter()), 'bump');
      expect(debugCallerName(_ffJsAsyncStart, Counter()), 'early');
      expect(debugCallerName(_ffJsInlined, Counter()), isNull);
      expect(debugCallerName(_ffJsAsyncResumed, Counter()), isNull);
    });
    test('a top-level async body is not a method (`main\$body`)', () {
      expect(debugCallerName(_ffJsMainBody, Counter()), isNull);
    });
  });

  test('Firefox, dart2wasm: frames carry no names, none is guessed', () {
    expect(debugCallerName(_ffWasmMethod, Counter()), isNull);
  });
}

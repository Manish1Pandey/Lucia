// FR-03 method names from Safari (WebKit) and Firefox stack traces.
//
// Safari traces are recorded from real runs, not written by hand: Safari
// 27.2 (WebKit 605.1.15) on macOS, Dart 3.12 / Flutter 3.50.1, December
// 2026. A small app drove Lucia store changes (the stores below) in the
// browser through a copy of Lucia whose `_callerName` also kept each trace
// it read, and posted the traces back. Builds: `dart compile js -O1`
// (dart2js, names kept), `dart compile js -O2` (minified), `dart compile
// wasm -O1 --no-strip-wasm` (dart2wasm) and `flutter run -d web-server`
// (dartdevc, source-mapped by Flutter's stack-trace mapper). Only the
// checkout path in dart2wasm closure names is shortened to `file:///app/`,
// and traces are cut after the frames that matter.
//
// Firefox was not installed on the recording machine. Its frames have the
// same `member@url:line:col` shape as Safari's (MDN, `Error.prototype.stack`)
// and dart2js emits methods with their own names (`plus$0() {...}`), so the
// recorded Safari dart2js traces stand for Firefox too. The Firefox-only
// shapes tested below are copied from package:stack_trace 1.12.2, whose
// tests record real Firefox traces: `zip/<@https://example.com/stuff.js:0`
// (an anonymous function in `zip`), `Foo._bar@…` (a qualified member),
// `async*action@…` (a frame from before an `await`) and the dart2wasm frame
// `main tear-off trampoline@http://localhost:8080/test.wasm:wasm-function[794]:0x14387`.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show debugCallerName;

// The recording app's stores (method bodies as recorded).
class Counter extends Store<int> {
  Counter() : super(0);
  void plus() => set(state + 1);
}

class Users extends AsyncStore<String> {}

// safari_dart2js.json: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15
const _safariJsPlus = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
plus\$0@http://127.0.0.1:8787/main.dart.js:8717:25
@http://127.0.0.1:8787/main.dart.js:1154:45
@http://127.0.0.1:8787/main.dart.js:8833:31
@http://127.0.0.1:8787/main.dart.js:3150:19
''';

const _safariJsSetter = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
set\$value2@http://127.0.0.1:8787/main.dart.js:8723:18
call\$0@http://127.0.0.1:8787/main.dart.js:8887:24
@http://127.0.0.1:8787/main.dart.js:8833:31
''';

const _safariJsGetter = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
get\$total2@http://127.0.0.1:8787/main.dart.js:8727:19
call\$0@http://127.0.0.1:8787/main.dart.js:8894:31
@http://127.0.0.1:8787/main.dart.js:8833:31
''';

const _safariJsClosure = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
call\$1@http://127.0.0.1:8787/main.dart.js:8764:23
forEach\$1@http://127.0.0.1:8787/main.dart.js:5155:17
viaClosure\$0@http://127.0.0.1:8787/main.dart.js:8720:41
@http://127.0.0.1:8787/main.dart.js:1154:45
''';

const _safariJsBatch = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
call\$0@http://127.0.0.1:8787/main.dart.js:8771:23
batch@http://127.0.0.1:8787/main.dart.js:4506:25
viaBatch\$0@http://127.0.0.1:8787/main.dart.js:8731:21
@http://127.0.0.1:8787/main.dart.js:1154:45
''';

const _safariJsUpdate = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
\$set\$1@http://127.0.0.1:8787/main.dart.js:8544:25
update\$1@http://127.0.0.1:8787/main.dart.js:8708:19
viaUpdate\$0@http://127.0.0.1:8787/main.dart.js:8734:27
@http://127.0.0.1:8787/main.dart.js:1154:45
''';

const _safariJsStatic = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
Counter_create@http://127.0.0.1:8787/main.dart.js:4844:16
@http://127.0.0.1:8787/main.dart.js:8833:31
@http://127.0.0.1:8787/main.dart.js:3150:19
''';

const _safariJsConstructor = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
Counter\$named@http://127.0.0.1:8787/main.dart.js:4839:16
Counter___named_tearOff@http://127.0.0.1:8787/main.dart.js:4834:29
@http://127.0.0.1:8787/main.dart.js:8833:31
''';

const _safariJsResumed = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
@http://127.0.0.1:8787/main.dart.js:8751:33
@http://127.0.0.1:8787/main.dart.js:3150:19
call\$2@http://127.0.0.1:8787/main.dart.js:6371:22
call\$1@http://127.0.0.1:8787/main.dart.js:6359:38
_runUnaryZoned\$2\$3@http://127.0.0.1:8787/main.dart.js:6826:31
call\$0@http://127.0.0.1:8787/main.dart.js:6701:56
''';

const _safariJsTopLevel = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
call\$0@http://127.0.0.1:8787/main.dart.js:8875:23
@http://127.0.0.1:8787/main.dart.js:8833:31
@http://127.0.0.1:8787/main.dart.js:3150:19
call\$2@http://127.0.0.1:8787/main.dart.js:6371:22
_asyncStartSync@http://127.0.0.1:8787/main.dart.js:3114:26
\$call\$body\$main_run@http://127.0.0.1:8787/main.dart.js:8849:31
call\$2@http://127.0.0.1:8787/main.dart.js:8852:38
@http://127.0.0.1:8787/main.dart.js:4897:45
''';

const _safariJsAsyncStart = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
@http://127.0.0.1:8787/main.dart.js:7821:49
@http://127.0.0.1:8787/main.dart.js:3150:19
call\$2@http://127.0.0.1:8787/main.dart.js:6371:22
_asyncStartSync@http://127.0.0.1:8787/main.dart.js:3114:26
load\$body\$AsyncStore@http://127.0.0.1:8787/main.dart.js:7943:31
load\$1@http://127.0.0.1:8787/main.dart.js:7798:39
refresh\$0@http://127.0.0.1:8787/main.dart.js:8783:25
@http://127.0.0.1:8787/main.dart.js:1154:45
@http://127.0.0.1:8787/main.dart.js:8833:31
''';

const _safariJsAsyncResumed = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_setSlow\$2@http://127.0.0.1:8787/main.dart.js:8591:24
_set\$2@http://127.0.0.1:8787/main.dart.js:8550:25
@http://127.0.0.1:8787/main.dart.js:7847:35
@http://127.0.0.1:8787/main.dart.js:3150:19
call\$2@http://127.0.0.1:8787/main.dart.js:6371:22
call\$1@http://127.0.0.1:8787/main.dart.js:6359:38
_runUnaryZoned\$2\$3@http://127.0.0.1:8787/main.dart.js:6826:31
call\$0@http://127.0.0.1:8787/main.dart.js:6701:56
''';

const _safariJsListCell = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_changed\$1@http://127.0.0.1:8787/main.dart.js:7975:24
_addSlow\$1@http://127.0.0.1:8787/main.dart.js:8121:23
add\$1@http://127.0.0.1:8787/main.dart.js:8105:25
addItem2\$1@http://127.0.0.1:8787/main.dart.js:8817:30
call\$0@http://127.0.0.1:8787/main.dart.js:8900:63
@http://127.0.0.1:8787/main.dart.js:8833:31
''';

const _safariJsListCellInlined = '''
StackTrace_current@http://127.0.0.1:8787/main.dart.js:3741:47
_callerName@http://127.0.0.1:8787/main.dart.js:4198:39
_methodName\$2@http://127.0.0.1:8787/main.dart.js:8650:25
_report\$3@http://127.0.0.1:8787/main.dart.js:8603:35
_changed\$1@http://127.0.0.1:8787/main.dart.js:7975:24
_addSlow\$1@http://127.0.0.1:8787/main.dart.js:8121:23
add\$1@http://127.0.0.1:8787/main.dart.js:8105:25
call\$0@http://127.0.0.1:8787/main.dart.js:8881:45
@http://127.0.0.1:8787/main.dart.js:8833:31
@http://127.0.0.1:8787/main.dart.js:3150:19
''';

// safari_dart2js_min.json: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15
const _safariJsMinified = '''
fO@http://127.0.0.1:8786/main.dart.js:1683:26
h8@http://127.0.0.1:8786/main.dart.js:1888:17
af@http://127.0.0.1:8786/main.dart.js:4023:7
aR@http://127.0.0.1:8786/main.dart.js:4001:7
bE@http://127.0.0.1:8786/main.dart.js:3994:53
D@http://127.0.0.1:8786/main.dart.js:3977:23
c_@http://127.0.0.1:8786/main.dart.js:4052:19
@http://127.0.0.1:8786/main.dart.js:450:79
@http://127.0.0.1:8786/main.dart.js:4085:7
@http://127.0.0.1:8786/main.dart.js:1389:65
''';

// safari_wasm.json: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15
const _safariWasmPlus = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
Counter.plus tear-off trampoline@M:wasm-function[727]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
main closure run at file:///app/web/main.dart:76:19@M:wasm-function[139]
main inner@M:wasm-function[135]
_invokeMain@M:wasm-function[74]
''';

const _safariWasmSetter = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
Counter.value2@M:wasm-function[688]
closure wrapper at file:///app/web/main.dart:94:31 trampoline@M:wasm-function[149]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
''';

const _safariWasmGetter = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
Counter.total2@M:wasm-function[687]
closure wrapper at file:///app/web/main.dart:86:23 trampoline@M:wasm-function[144]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
''';

const _safariWasmBatch = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
closure wrapper at file:///app/web/main.dart:47:28 trampoline@M:wasm-function[686]
batch@M:wasm-function[638]
Counter.viaBatch@M:wasm-function[685]
Counter.viaBatch tear-off trampoline@M:wasm-function[684]
''';

const _safariWasmUpdate = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
Counter.viaUpdate@M:wasm-function[680]
Counter.viaUpdate tear-off trampoline@M:wasm-function[679]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
''';

const _safariWasmStatic = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
_StoreCore.set (checked entry)@M:wasm-function[720]
Counter.create tear-off trampoline@M:wasm-function[145]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
''';

const _safariWasmClosure = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
Counter.viaClosure tear-off trampoline@M:wasm-function[723]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
main closure run at file:///app/web/main.dart:76:19@M:wasm-function[139]
''';

const _safariWasmResumed = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
Counter.bump inner@M:wasm-function[722]
closure wrapper at org-dartlang-sdk:///lib/_internal/wasm/common/async_patch.dart:95:5 trampoline@M:wasm-function[724]
Zone._runUnaryZoned@M:wasm-function[230]
_Future._propagateToListeners@M:wasm-function[168]
_Future._completeWithValue@M:wasm-function[224]
''';

const _safariWasmTopLevel = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
_StoreCore.set (body)@M:wasm-function[681]
_StoreCore.set (checked entry)@M:wasm-function[720]
closure wrapper at file:///app/web/main.dart:91:25 trampoline@M:wasm-function[147]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
main closure run at file:///app/web/main.dart:76:19@M:wasm-function[139]
''';

const _safariWasmAsyncStart = '''
AsyncStore.load inner@M:wasm-function[691]
Users.refresh tear-off trampoline@M:wasm-function[689]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
main closure run at file:///app/web/main.dart:76:19@M:wasm-function[139]
main inner@M:wasm-function[135]
''';

const _safariWasmAsyncResumed = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_StoreCore._set@M:wasm-function[682]
AsyncStore.load inner@M:wasm-function[691]
closure wrapper at org-dartlang-sdk:///lib/_internal/wasm/common/async_patch.dart:115:5 trampoline@M:wasm-function[706]
Zone._runUnaryZoned@M:wasm-function[230]
_Future._propagateToListeners@M:wasm-function[168]
_Future._completeWithValue@M:wasm-function[224]
''';

const _safariWasmListCell = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_MixinApplication2&Store&ListMixin&_InPlace._changed@M:wasm-function[451]
ListCell.add (body)@M:wasm-function[442]
Todos.addItem2@M:wasm-function[441]
closure wrapper at file:///app/web/main.dart:98:33 trampoline@M:wasm-function[150]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
''';

const _safariWasmListCellInlined = '''
_StoreCore._methodName@M:wasm-function[472]
_StoreCore._report@M:wasm-function[453]
_MixinApplication2&Store&ListMixin&_InPlace._changed@M:wasm-function[451]
ListCell.add (body)@M:wasm-function[442]
closure wrapper at file:///app/web/main.dart:93:25 trampoline@M:wasm-function[148]
main closure run at file:///app/web/main.dart:76:19 inner@M:wasm-function[726]
main closure run at file:///app/web/main.dart:76:19@M:wasm-function[139]
''';

// safari_ddc.json: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Safari/605.1.15
const _safariDdcPlus = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28   current
package:lucia/src/core/naming.dart 129:28                            _callerName
package:lucia/src/core/store.dart 496:12                             <fn>
package:lucia/src/core/store.dart 433:11                             <fn>
package:lucia/src/core/store.dart 388:7                              <fn>
package:lucia/src/core/store.dart 358:7                              <fn>
package:capture_flutter/main.dart 59:15                              <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19  <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23  <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15  _asyncStartSync
''';

const _safariDdcGetter = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28       current
package:lucia/src/core/naming.dart 129:28                                _callerName
package:lucia/src/core/store.dart 496:12                                 <fn>
package:lucia/src/core/store.dart 433:11                                 <fn>
package:lucia/src/core/store.dart 388:7                                  <fn>
package:lucia/src/core/store.dart 358:7                                  <fn>
package:capture_flutter/main.dart 30:5                                   total
package:capture_flutter/main.dart 67:30                                  <fn>
package:capture_flutter/main.dart 59:15                                  <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19      <fn>
''';

const _safariDdcStatic = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28       current
package:lucia/src/core/naming.dart 129:28                                _callerName
package:lucia/src/core/store.dart 496:12                                 <fn>
package:lucia/src/core/store.dart 433:11                                 <fn>
package:lucia/src/core/store.dart 388:7                                  <fn>
package:lucia/src/core/store.dart 358:7                                  <fn>
package:capture_flutter/main.dart 26:30                                  <fn>
package:capture_flutter/main.dart 59:15                                  <fn>
''';

const _safariDdcResumed = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28       current
package:lucia/src/core/naming.dart 129:28                                _callerName
package:lucia/src/core/store.dart 496:12                                 <fn>
package:lucia/src/core/store.dart 433:11                                 <fn>
package:lucia/src/core/store.dart 388:7                                  <fn>
package:lucia/src/core/store.dart 358:7                                  <fn>
package:capture_flutter/main.dart 37:5                                   <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23      <fn>
dart-sdk/lib/async/future_impl.dart 961:44                               handleValueCallback
''';

const _safariDdcAsyncStart = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28       current
package:lucia/src/core/naming.dart 129:28                                _callerName
package:lucia/src/core/async.dart 168:18                                 <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15      _asyncStartSync
package:capture_flutter/main.dart 59:15                                  <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 537:15      _asyncStartSync
''';

const _safariDdcListCell = '''
dart-sdk/lib/_internal/js_dev_runtime/patch/core_patch.dart 749:28       current
package:lucia/src/core/naming.dart 129:28                                _callerName
package:lucia/src/core/store.dart 496:12                                 <fn>
package:lucia/src/core/store.dart 433:11                                 <fn>
package:lucia/src/core/collections.dart 74:7                             <fn>
package:lucia/src/core/collections.dart 338:5                            <fn>
package:lucia/src/core/collections.dart 324:7                            add
package:capture_flutter/main.dart 59:15                                  <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 618:19      <fn>
dart-sdk/lib/_internal/js_dev_runtime/patch/async_patch.dart 643:23      <fn>
''';

const _safariJsNative = '''
StackTrace_current@http://127.0.0.1:8790/main.dart.js:3785:47
_callerName@http://127.0.0.1:8790/main.dart.js:4259:39
_methodName\$2@http://127.0.0.1:8790/main.dart.js:8995:25
_report\$3@http://127.0.0.1:8790/main.dart.js:8948:35
_setSlow\$2@http://127.0.0.1:8790/main.dart.js:8936:24
_set\$2@http://127.0.0.1:8790/main.dart.js:8895:25
call\$1@http://127.0.0.1:8790/main.dart.js:9251:16
_callDartFunctionFast1@http://127.0.0.1:8790/main.dart.js:4133:31
@http://127.0.0.1:8790/main.dart.js:9240:23
forEach@[native code]
call\$0@http://127.0.0.1:8790/main.dart.js:9244:14
@http://127.0.0.1:8790/main.dart.js:9178:31
''';

/// [trace] with each Safari wasm frame `name@M:wasm-function[N]` written
/// the way Firefox writes it (package:stack_trace's Firefox sample).
String _asFirefoxWasm(String trace) => trace.replaceAllMapped(
  RegExp(r'@M:wasm-function\[(\d+)\]'),
  (m) => '@http://localhost:8080/test.wasm:wasm-function[${m[1]}]:0x14387',
);

void main() {
  group('FR-03 Safari, dart2js: bare function names', () {
    test('methods, setters, getters after Lucia\'s inherited members', () {
      expect(debugCallerName(_safariJsPlus, Counter()), 'plus');
      expect(debugCallerName(_safariJsSetter, Counter()), 'value2=');
      expect(debugCallerName(_safariJsGetter, Counter()), 'total2');
      expect(debugCallerName(_safariJsUpdate, Counter()), 'viaUpdate');
    });

    test('statics and named constructors', () {
      expect(debugCallerName(_safariJsStatic, Counter()), 'create');
      expect(debugCallerName(_safariJsConstructor, Counter()), '<init>');
    });

    test('a closure passed to Lucia (batch) leads to the method around it', () {
      expect(debugCallerName(_safariJsBatch, Counter()), 'viaBatch');
    });

    test('a closure that is not Lucia\'s has no known owner: no name, never '
        'the method that called it (forEach)', () {
      expect(debugCallerName(_safariJsClosure, Counter()), isNull);
      expect(debugCallerName(_safariJsNative, Counter()), isNull);
    });

    test('inlined into a closure of a top-level function: no name', () {
      expect(debugCallerName(_safariJsTopLevel, Counter()), isNull);
      expect(
        debugCallerName(_safariJsListCellInlined, ListCell<String>()),
        isNull,
      );
    });

    test('a ListCell change skips the members ListCell declares', () {
      expect(
        debugCallerName(_safariJsListCell, ListCell<String>()),
        'addItem2',
      );
    });

    test('the sync start of an async Lucia call reaches the store method', () {
      expect(debugCallerName(_safariJsAsyncStart, Users()), 'refresh');
    });

    test('an async body resumed after an await has no name', () {
      expect(debugCallerName(_safariJsResumed, Counter()), isNull);
      expect(debugCallerName(_safariJsAsyncResumed, Users()), isNull);
    });

    test('a member of the app\'s class named like a Lucia member of another '
        'store class is the caller', () {
      // `add` is ListCell's, not Counter's.
      final trace = _safariJsPlus.replaceFirst(r'plus$0@', r'add$1@');
      expect(debugCallerName(trace, Counter()), 'add');
    });

    test('minified release builds: no names, never a minified one', () {
      expect(debugCallerName(_safariJsMinified, Counter()), isNull);
    });
  });

  group('FR-03 Safari, dart2wasm: the top frames are dropped', () {
    test('methods, setters, getters, statics, closures', () {
      expect(debugCallerName(_safariWasmPlus, Counter()), 'plus');
      expect(debugCallerName(_safariWasmSetter, Counter()), 'value2');
      expect(debugCallerName(_safariWasmGetter, Counter()), 'total2');
      expect(debugCallerName(_safariWasmUpdate, Counter()), 'viaUpdate');
      expect(debugCallerName(_safariWasmBatch, Counter()), 'viaBatch');
      expect(debugCallerName(_safariWasmStatic, Counter()), 'create');
      // The closure was inlined into the method's tear-off.
      expect(debugCallerName(_safariWasmClosure, Counter()), 'viaClosure');
    });

    test('mixin applications and ListCell members are Lucia\'s', () {
      expect(
        debugCallerName(_safariWasmListCell, ListCell<String>()),
        'addItem2',
      );
      expect(
        debugCallerName(_safariWasmListCellInlined, ListCell<String>()),
        isNull,
      );
      expect(debugCallerName(_safariWasmTopLevel, Counter()), isNull);
    });

    test('an app async body names its method, as in V8; a Lucia async body '
        'resumed by the event loop has no name', () {
      expect(debugCallerName(_safariWasmResumed, Counter()), 'bump');
      expect(debugCallerName(_safariWasmAsyncResumed, Users()), isNull);
    });

    test('without the frame of _callerName or its callers: no name', () {
      expect(debugCallerName(_safariWasmAsyncStart, Users()), isNull);
    });

    test('older Safari: <?>.wasm-function[name]@[wasm code]', () {
      final older = _safariWasmPlus.replaceAllMapped(
        RegExp(r'^(.*)@M:wasm-function\[\d+\]$', multiLine: true),
        (m) => '<?>.wasm-function[${m[1]}]@[wasm code]',
      );
      expect(
        older,
        contains(
          '<?>.wasm-function[Counter.plus tear-off '
          'trampoline]@[wasm code]',
        ),
      );
      expect(debugCallerName(older, Counter()), 'plus');
    });
  });

  group('FR-03 Safari, dartdevc: source-mapped, tail calls dropped', () {
    test('a getter keeps its name', () {
      expect(debugCallerName(_safariDdcGetter, Counter()), 'total');
    });

    test('members Safari prints as <fn>, and methods dropped by tail calls, '
        'have no name', () {
      expect(debugCallerName(_safariDdcPlus, Counter()), isNull);
      expect(debugCallerName(_safariDdcStatic, Counter()), isNull);
      expect(debugCallerName(_safariDdcResumed, Counter()), isNull);
      expect(debugCallerName(_safariDdcAsyncStart, Users()), isNull);
      expect(debugCallerName(_safariDdcListCell, ListCell<String>()), isNull);
    });
  });

  group('FR-03 Firefox', () {
    test('dart2js: bare names as in Safari', () {
      expect(debugCallerName(_safariJsPlus, Counter()), 'plus');
    });

    test('dart2js: an anonymous function named after its parent '
        '(zip/<) is an async body', () {
      String firefox(String trace) => trace.replaceAll(
        RegExp(r'^@\S+$', multiLine: true),
        'zip/<@https://example.com/stuff.js:0',
      );
      expect(firefox(_safariJsAsyncStart), contains('zip/<@'));
      expect(debugCallerName(firefox(_safariJsAsyncStart), Users()), 'refresh');
      expect(debugCallerName(firefox(_safariJsResumed), Counter()), isNull);
      expect(
        debugCallerName(
          _safariJsResumed.replaceAll(
            RegExp(r'^@\S+$', multiLine: true),
            r'.convertDartClosureToJS/$function</<@https://example.com/stuff.dart.js:560',
          ),
          Counter(),
        ),
        isNull,
      );
    });

    test('qualified members (Foo._bar@…) read like V8 frames', () {
      final trace = _safariJsPlus.replaceFirst(
        RegExp(r'plus\$0@\S+'),
        'Foo._bar@https://example.com/stuff.js:18056:12',
      );
      expect(debugCallerName(trace, Counter()), '_bar');
    });

    test('async* frames are from before an await: no name', () {
      final trace = _safariJsPlus.replaceFirst(
        RegExp(r'plus\$0@\S+'),
        'async*action@/home/user/run_wasm.js:353:44',
      );
      expect(debugCallerName(trace, Counter()), isNull);
    });

    test('dart2wasm: name@url:wasm-function[N]:0x…', () {
      expect(
        debugCallerName(_asFirefoxWasm(_safariWasmPlus), Counter()),
        'plus',
      );
      expect(
        debugCallerName(
          _asFirefoxWasm(_safariWasmListCell),
          ListCell<String>(),
        ),
        'addItem2',
      );
      final topLevel = _safariWasmPlus.replaceFirst(
        RegExp(r'Counter\.plus tear-off trampoline@\S+'),
        'main tear-off trampoline@http://localhost:8080/test.wasm:'
        'wasm-function[794]:0x14387',
      );
      expect(debugCallerName(topLevel, Counter()), isNull);
    });
  });
}

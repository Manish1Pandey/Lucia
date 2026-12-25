part of '../core.dart';

// Reads the name of the store method that called into Lucia from the stack
// (FR-03). These trace formats are understood:
//
// * Dart VM: `#3      CounterStore.increment (package:app/counter.dart:9:5)`.
// * dartdevc, debug web builds (`flutter run -d chrome`), source-mapped:
//   `package:app/counter.dart 9:5     increment`. Members carry no class
//   name (`plus`, `get total`, `[_load]`, `<fn>` for closures). Safari
//   prints `<fn>` for most members, and its proper tail calls drop the
//   frame of a method that ends in `=> set(...)`: such a change has no
//   name there, or the name of the method that called that one.
// * dart2js in V8 (Chrome, Edge): `at CounterStore.increment$0 (http://…)`.
//   The type is the receiver's class, so Lucia's inherited store members
//   show up under the app's class name (`CounterStore.set$1`). Async
//   bodies are anonymous (`at http://…`).
// * dart2js in Safari (WebKit) and Firefox: `increment$0@http://…:9:5`,
//   the bare function name without a class; `Counter_create` for a static
//   member, `Counter$named` for a named constructor, `call$0` for every
//   closure, `@http://…` for an anonymous function (Firefox: a name with
//   `/` or `<`, as `zip/<`), `forEach@[native code]` for a built-in.
//   Lucia's frames are told apart by the members the changed store's
//   class inherits (or, for Lucia's final store classes, declares).
// * dart2wasm in V8: `at M.CounterStore.increment (http://…wasm…)`, with
//   the declaring class; `inner` marks an async body, `closure at <uri>` a
//   closure, `_MixinApplication3&Store&_InPlace` a mixin application.
// * dart2wasm in Safari: `CounterStore.increment@M:wasm-function[714]`
//   (older Safari: `<?>.wasm-function[CounterStore.increment]@[wasm
//   code]`), in Firefox `CounterStore.increment@http://…wasm:wasm-
//   function[714]:0x1f3`. Safari drops the trace's top frames, this
//   function's own among them, so its direct callers stand in for it.
//
// Minified release web builds and obfuscated builds carry no names; they
// are recognized by `_callerName`'s own frame not showing by name.

/// A Dart VM frame.
final RegExp _vmFrame = RegExp(r'^#\d+\s+(.+?) \((.+)\)$');

/// A source-mapped dartdevc frame: location, line[:column], member.
final RegExp _mappedFrame = RegExp(r'^(\S+)\s+\d+(?::\d+)?\s+(.+)$');

/// A V8 frame with a name: `at [new ]name (location)`.
final RegExp _jsFrame = RegExp(r'^at (?:new )?(.+?) \((.+)\)$');

/// A V8 frame of an anonymous function: `at http://host/main.dart.js:9:5`.
final RegExp _jsAnonymous = RegExp(r'^at [^ ()]+:\d+:\d+$');

/// A Safari or Firefox frame of a JavaScript function: `member@url:line:col`
/// (`member` empty for an anonymous function; no `member@` at all in some
/// Safari frames; no column in older Firefox ones).
final RegExp _atFrame = RegExp(r'^(?:(.*)@)?(\S+?):\d+(?::\d+)?$');

/// A Safari or Firefox frame of a WebAssembly function:
/// `member@M:wasm-function[714]` (Safari) or
/// `member@http://host/main.wasm:wasm-function[714]:0x1f3` (Firefox).
final RegExp _atWasmFrame = RegExp(
  r'^(.*)@\S*wasm-function\[\d+\](?::0x[0-9a-fA-F]+)?$',
);

/// An older Safari frame of a WebAssembly function:
/// `<?>.wasm-function[member]@[wasm code]`.
final RegExp _oldSafariWasmFrame = RegExp(
  r'^<\?>\.wasm-function\[(.*)\]@\[wasm code\]$',
);

/// A Safari frame of a built-in function: `forEach@[native code]`.
final RegExp _nativeFrame = RegExp(r'^(?:.*@)?\[native code\]$');

/// A dart2js closure in a Safari or Firefox frame (`call$0`, `call$1$1`) or
/// the body of an async local function (`$call$body$main_run`).
final RegExp _bareClosure = RegExp(r'^(?:call|\$call\$body)\$');

/// A dart2js async body of a top-level function in a Safari or Firefox
/// frame: `main$body` (a method's names its class: `load$body$AsyncStore`).
final RegExp _topLevelBody = RegExp(r'^[^$]+\$body$');

/// A dart2js named constructor in a Safari or Firefox frame:
/// `Counter$named`.
final RegExp _bareConstructor = RegExp(r'^(_?[A-Z][A-Za-z0-9]*)\$');

/// The kind of a dart2wasm function, after its name: ` inner` (an async
/// body), ` (body)`, ` (checked entry)`, ` tear-off trampoline`, ...
final RegExp _wasmKind = RegExp(
  r'(?: inner| \([a-z ]+\)| tear-off| trampoline| dynamic call entry'
  r'| implicit [gs]etter)+$',
);

/// A dart2wasm closure: `CounterStore.increment closure at <uri>`, or
/// `main closure run at <uri>` for a local function.
final RegExp _wasmClosure = RegExp(r' closure (?:\S+ )?at ');

/// A dart2js closure class: `CounterStore_increment_closure`, with the
/// enclosing method after the class name.
final RegExp _jsClosure = RegExp(
  r'^(_?[A-Z][A-Za-z0-9]*)_(_?\$?[A-Za-z][A-Za-z0-9]*)_+closure\d*$',
);

/// A dart2js static member compiled as `Object.CounterStore_create`.
final RegExp _jsStatic = RegExp(r'^(_?[A-Z][A-Za-z0-9]*)_([A-Za-z]\w*)$');

/// The last part of a dart2js mixin application class name.
final RegExp _lastPart = RegExp(r'(?:^|_)(_?[A-Za-z][A-Za-z0-9]*)$');

/// This function's own frame, or that of one of its two callers: dart2wasm
/// in Safari drops the top frames of a trace, this function's among them.
final RegExp _selfFrame = RegExp(
  r'\b(?:_callerName|_methodName|_nameNow|_traceNow)\b',
);

/// Lucia's own classes, mixins, extensions and top-level functions in this
/// library: web builds have no `package:` URI on most frames, so Lucia's
/// frames are told apart by these names there. `test/web_naming_names_test.dart`
/// checks the set against the sources.
const Set<String> _luciaNames = {
  // lib/src/data (own libraries; listed so web frames are skipped too)
  'CachedQuery', 'QueryCell', '_fetchTask', 'PagedCell', 'PageResult', //
  'MutationOptimistic', 'SyncQueue', 'SyncJob', '_jobTask', //
  'QueueCell', '_QueueView', 'DerivedStore', '_taggedFactory', 'storeRefTag', //
  '_OptIn', 'StoreHooks', '_optIn', '_useEquals', '_vetting', //
  '_reportable', '_observerSet', //
  '_addInterceptor', //
  '_removeInterceptor', '_StoreHooking', '_hookError', 'Concurrency', //
  '_ActionLane', '_laneAction', '_importLog', '_importValue', 'untracked', //
  '_asyncKind', //
  'onCleanup', '_runCleanups', 'reaction', '_Reaction', '_storeListen', //
  'Linked', 'Source', 'Atom', '_AtomNode', 'debugTrackerReadNothing', //
  '_debugDerivedReadSomething', 'ListChange', 'ChangeKind', 'SetChange', //
  'MapChange', '_addChangeEmitter', '_emitCollectionChange', //
  'ListCellChanges', 'SetCellChanges', 'MapCellChanges', '_listChange', //
  '_hintListOp', '_endListHint', '_rangeFits', '_looksSealed', //
  'debugInlineReloadDeriveds', //
  '_Delta', '_listDelta', '_setDelta', '_mapDelta', 'ClearableStorage', //
  'LuciaStorageClear',
  '_CollectionHooks',
  '_CollectionExtras',
  '_Opened',
  'PersistedAsyncStore', //
  'PersistedAsyncCell', '_hookCollection', '_scalarFromJson', //
  '_saveCollection', '_wantsBefore', //
  '_needsFromJson', '_jsonList', '_sealSaved', '_openSaved', '_earlier', //
  '_currentStorage', '_requireStorage', '_testStorage', '_defaultStorage', //
  'Breadcrumbs', 'CrashReport', //
  '_CallbackSink', '_CallbackAnalytics', '_CallbackCrashes', '_StateCrumb', //
  '_redactText', '_redactValue', '_redactMap', '_forgetLastLine', //
  '_serviceCrumb', '_typeName', '_redactState', '_briefMany', //
  'Translations', //
  'AsyncStoreFuture', 'AsyncDerived', '_DisposeCallback', '_StateStream', //
  'ReadableStream', '_StoreSubscription', '_mapValue', '_disposedBeforeData', //
  '_nextResult', '_asyncDerivedKey', '_runDisposeHooks', '_onDisposeOf', //
  '_listenToKey',
  '_stopListening',
  '_listenToStream',
  '_subscribe',
  '_until', //
  'ActionRule', 'Analytics', 'Async', 'AsyncCell', 'AsyncData', //
  'AsyncError',
  'AsyncLoading',
  'AsyncStore',
  'BatchSink',
  'Cell',
  '_IntCell', '_IntCellInt', 'luciaShownType', '_sameAsValue',
  '_traceLineWanted', //
  'CellOf', 'ConsoleSink', 'CrashReporter', 'Derived', 'Disposable', //
  'Effect', 'Family', 'ListCell', 'LogLevel', 'LogRecord', 'LogSink', //
  'IntListCell', 'ItemsCell', //
  'LeanIntCell', 'LeanDoubleCell', 'LeanBoolCell', 'LeanStringCell', //
  'LeanCell', '_LeanBase', '_LeanLink', '_LeanMark', //
  '_leanReadUntracked', '_leanChangedAfterDispose', //
  'Logger', 'Lucia', 'LuciaEnv', 'LuciaObserver', 'LuciaStorage', //
  'MapCell', 'MemorySink', 'MemoryStorage', 'MultiAnalytics', //
  'MultiCrashReporter', 'MultiObserver', 'Mutation', 'Persist', //
  'PersistedCell', '_isJsonScalar', 'storeRefInstances', //
  'resetStoreRefsExcept', 'luciaOwnerOf', //
  'Readable', 'ReportableError', 'RetryPolicy', 'SetCell', 'Store', //
  'StoreFamilyRef', 'StoreFields', 'StoreRef', 'Tracker', 'Transition', //
  'TransitionLog', 'Undo', '_Action', '_Base', '_ChangeClock', '_Dep', //
  '_Many', //
  '_InPlace', '_InPlaceUpdate', '_Run', '_Selection', '_StoreCore', //
  '_StoreExtras', '_TaskState', '_afterCreate', '_callListener', //
  '_callObserver', '_callerName', '_guardObserver', '_guardService', //
  '_isEmpty', '_jsonSafe', '_jsonValue', '_logJson', '_noop', //
  '_postChanged', '_postFrom', '_refreshSlowSet', '_registerExtensions', //
  '_serviceError', '_serviceTransition', '_settled', '_storeCreated', //
  '_storesJson', //
  '_untracked', '_unwindTo', '_updateReporting', 'batch', //
  '_followerFailed', '_tick', '_clockNow', //
  'debugListenerCount', 'debugReplaceState', 'inCancelledRun', //
  'debugSetTakesFastPath', //
  'isLuciaStore', 'markStoreReady', 'onRunCancel', //
  'luciaOutsideRun', 'luciaReportStoreError', //
  'setStoreRefScopedLookup', '_callerNameIn', '_vmMethod', '_methodOf', //
  '_mappedMethod', '_jsMethod', '_jsName', '_declaringType', //
  '_isTypeName', '_membersOf', 'debugCallerName', //
  '_LiveView', '_ListView', '_SetView', '_MapView', '_runAction', //
  '_actionZone', '_keptActionZone', '_forgetActionZones', '_observeAction', //
  '_laneActionIn', '_reportActionFuture', //
  '_reportActionError', '_markReported', '_wasReported', '_isDisposed', //
  'storeRefFamilyCreate', '_expandable', 'debugReassembleDerived', '_brief', //
  '_typedMethod', '_wasmMethod', '_bareMethod', '_afterAsyncBody', //
  '_devToolsOnCreate', '_pruneTracked', '_devToolsStoresJson', //
  'debugResetDisposedWarnings', '_debugName', '_debugReadUntracked', //
  '_debugChanged', '_debugChangedAfterDispose', //
  'devToolsJsonValue', 'devToolsRegister', '_QueryDevTools', '_QueryStats', //
  '_SyncDevTools', '_releaseHeld', '_flushPendingNotify', //
  '_unqueueFlushing', //
  '_labelOf', '_markCleared', '_clearedSince', '_dropSavesForClear', //
  '_dropSavesForKey', '_EmitFrame', '_emittingCells', //
  '_resaveUnlessClearedAgain', '_Clear', //
};

/// Members an app's store inherits from `_Base`, `_StoreCore` and `Store`
/// that lead into this function. dart2js names a frame after the receiver,
/// so these show up as `CounterStore.set$1`. Hooks an app overrides
/// (`onReady`, `dispose`, ...) are not listed: their frames are the app's.
const Set<String> _storeMembers = {
  '_addObserver', '_checkAction', '_ensureFresh', '_execute', //
  '_inCancelledRun', '_markReady', '_methodName', '_nameNow', '_notify', //
  '_traceNow', '_nameFrom', 'notify', '_accepts', //
  '_importable', '_jsonList', '_jsonMap', //
  '_notifyNow', '_notifyUnbatched', '_onChanged', '_onFirstListener', //
  '_onNoListeners', '_prepare', '_read', '_removeObserver', //
  '_replaceForTest', '_report', '_reportError', '_restart', '_select', //
  '_crumb', '_updateCell', 'devToolsStores', //
  '_set', '_setSlow', '_start', '_travelTo', '_unwatched', 'action', //
  'addListener', 'debounced', 'droppable', 'effect', 'once', //
  'removeListener', 'restartable', 'select', 'sequential', 'set', //
  'throttled', 'track', 'update', 'subscribe', //
  'runTask', //
};

/// Members an app's store inherits from `AsyncStore`, `Undo` and `Persist`.
const Set<String> _asyncMembers = {
  '_retries', 'load', 'loadWithProgress', '_reportProgress', 'listenTo', //
};
const Set<String> _undoMembers = {
  '_record', '_replay', 'clearHistory', 'redo', 'undo', '_moveHistory', //
};
const Set<String> _persistMembers = {
  '_restore', '_save', '_scheduleSave', 'clearPersisted', //
};

/// Members Lucia's final store classes declare (their dart2js names, as
/// `debugCallerName` reads them: `indexSet` for `[]=`, `length=` for a
/// setter). The app cannot subclass these classes, so in a Safari or
/// Firefox frame, which has no class name, a member of the changed store's
/// class is Lucia's. `test/web_naming_names_test.dart` checks the sets
/// against the sources.
const Set<String> _inPlaceMembers = {
  '_hooks', 'canRedo', 'canUndo', 'clearHistory', 'clearPersisted', //
  'redo', 'undo', //
  '_assign', '_before', '_changed', '_open', '_openSlow', '_replaceForTest', //
  '_interceptSet', '_refusedRemoval', //
  '_sameContents', '_saved', '_snapshot', '_subscribe', '_track', //
  '_travelTo', 'peek', 'set', 'state', 'update', //
};
const Set<String> _listCellMembers = {
  '_addSlow', '_assign', '_equalAt', '_items', '_removeWhere', '_reorder', //
  '_sameContents', '_setAtSlow', '_snapshot', 'add', 'addAll', 'clear', //
  'contains', 'fillRange', 'first', 'first=', 'forEach', 'index', //
  'indexOf', 'indexSet', 'insert', 'insertAll', 'isEmpty', 'isNotEmpty', //
  'iterator', 'last', 'last=', 'length', 'length=', 'remove', 'removeAt', //
  'removeLast', 'removeRange', 'removeWhere', 'replaceRange', //
  'retainWhere', 'set', 'setAll', 'setRange', 'shuffle', 'sort', //
  'sublist', 'toList', 'toString', //
  'fold', 'reduce', 'every', 'any', 'firstWhere', 'lastWhere', //
  'singleWhere', 'indexWhere', //
};
const Set<String> _itemsCellMembers = {
  '_addSlow', '_assign', '_sameContents', '_setAtSlow', '_snapshot', //
  '_view', 'add', 'addAll', 'clear', 'contains', 'first', 'forEach', //
  'index', 'indexOf', 'indexSet', 'insert', 'isEmpty', 'isNotEmpty', //
  'last', 'length', 'remove', 'removeAt', 'removeLast', 'removeWhere', //
  'set', 'toList', 'toString', //
};
const Set<String> _setCellMembers = {
  '_assign', '_removeWhere', '_sameContents', '_snapshot', 'add', 'addAll', //
  'clear', 'contains', 'isEmpty', 'isNotEmpty', 'iterator', 'length', //
  'lookup', 'remove', 'removeAll', 'removeWhere', 'retainAll', //
  'retainWhere', 'set', 'toSet', 'toString', //
};
const Set<String> _mapCellMembers = {
  '_assign', '_sameContents', '_snapshot', 'addAll', 'addEntries', 'clear', //
  'containsKey', 'containsValue', 'entries', 'forEach', 'index', //
  'indexSet', 'isEmpty', 'isNotEmpty', 'keys', 'length', 'putIfAbsent', //
  'remove', 'removeWhere', 'set', 'toString', 'update', 'updateAll', //
  'values', //
};
const Set<String> _queueCellMembers = {
  '_assign', '_removeWhere', '_sameContents', '_snapshot', 'add', 'addAll', //
  'addFirst', 'addLast', 'cast', 'clear', 'contains', 'first', 'isEmpty', //
  'isNotEmpty', 'iterator', 'last', 'length', 'remove', 'removeFirst', //
  'removeLast', 'removeWhere', 'retainWhere', 'set', 'toString', //
};
const Set<String> _cellMembers = {
  'notify',
  'set',
  'toString',
  'update',
  'value',
  'value=',
};
const Set<String> _mutationMembers = {
  'error', 'isIdle', 'isRunning', 'reset', 'run', //
};
const Set<String> _asyncCellMembers = {
  '_load', 'load', 'loadDebounced', 'reload', 'set', '_open', //
  'loadWithProgress', 'listenTo', //
};

/// Marks a frame that belongs to Lucia (skip it and read on).
const String _skip = '\u0000';

/// Marks a Lucia frame of a closure or of an async body resumed after an
/// `await` (dart2js, dart2wasm). Such a frame is called by the event loop
/// or a zone, not by a store method, so the frame after it is not the
/// caller.
const String _resumed = '\u0001';

/// Name of the store method that called into Lucia, read from the stack
/// (FR-03), on the Dart VM and in web builds (dartdevc, dart2js,
/// dart2wasm) in V8, Safari and Firefox; [store] is the store being
/// changed, if any. Skips Lucia's
/// own frames and SDK frames; returns null when the first remaining frame
/// is not a class method (for example a test body), and when the trace
/// carries no names (obfuscated VM builds, minified release web builds).
@pragma('vm:never-inline')
@pragma('dart2js:noInline')
@pragma('wasm:never-inline')
String? _callerName([Object? store]) =>
    _minifiedJs ? null : _callerNameIn(StackTrace.current.toString(), store);

/// A minified dart2js build: its frames carry no names, so [_callerNameIn]
/// would return null for every trace. Answering null up front lets
/// dart2js drop the trace parser and its patterns from such builds.
const bool _minifiedJs = bool.fromEnvironment('dart.tool.dart2js.minify');

/// [_callerName] for [trace]. For tests: `debugCallerName`.
String? _callerNameIn(String trace, Object? store) {
  Set<String>? members;
  var self = false;
  var resumed = false;
  // dart2js: an anonymous async body was just seen; it is a synchronous
  // start when `_asyncStartSync` follows, else it was resumed
  // (`_afterAsyncBody`).
  var asyncBody = false;
  // dartdevc: an app closure was just seen (see the `_mappedFrame` case).
  var mappedAsyncBody = false;
  for (final raw in trace.split('\n')) {
    final line = raw.trim();
    final String? name;
    if (_vmFrame.firstMatch(line) case final vm?) {
      name = _vmMethod(vm.group(1)!, vm.group(2)!);
    } else if (_jsFrame.firstMatch(line) case final js?) {
      final member = js.group(1)!;
      if (asyncBody) {
        switch (_afterAsyncBody(member)) {
          case true:
            continue;
          case false:
            asyncBody = false;
            continue;
          case null:
            return null;
        }
      }
      name = _jsMethod(member, js.group(2)!, members ??= _membersOf(store));
    } else if (_jsAnonymous.hasMatch(line)) {
      if (self) asyncBody = true;
      continue;
    } else if (_atWasmFrame.firstMatch(line) ??
            _oldSafariWasmFrame.firstMatch(line)
        case final wasm?) {
      name = _wasmMethod(wasm.group(1)!);
    } else if (_atFrame.firstMatch(line) case final at?) {
      // Firefox's own built-ins.
      if (at.group(2) == 'self-hosted') continue;
      final member = at.group(1) ?? '';
      // Firefox: `async*name@…` frames are from before an `await`; the
      // synchronous part of the stack ended without a name.
      if (member.contains('*')) {
        if (self) return null;
        continue;
      }
      // An anonymous function: Safari prints no name, Firefox one with
      // `/` (`zip/<`) or `<`.
      if (member.isEmpty || member.contains('/') || member.endsWith('<')) {
        if (self) asyncBody = true;
        continue;
      }
      if (asyncBody) {
        switch (_afterAsyncBody(member)) {
          case true:
            continue;
          case false:
            asyncBody = false;
            continue;
          case null:
            return null;
        }
      }
      members ??= _membersOf(store);
      name = member.contains('.')
          // Older Firefox: `Counter.plus$0`, sometimes with a leading dot.
          ? _typedMethod(
              member.startsWith('.') ? member.substring(1) : member,
              members,
            )
          : _bareMethod(member, members);
    } else if (_nativeFrame.hasMatch(line)) {
      continue;
    } else if (_mappedFrame.firstMatch(line) case final mapped?) {
      final member = mapped.group(2)!.trim();
      final location = mapped.group(1)!;
      if (mappedAsyncBody) {
        // dartdevc: the frames after an app closure (`<fn>`). The async
        // machinery's closures (and package:stack_trace's zone frames, as
        // in `flutter test`) lead on; `_asyncStartSync` means the closure
        // was an async body started synchronously, so its method follows.
        // Anything else: a plain closure, or a body resumed after an await.
        if (member == '_asyncStartSync' && location.startsWith('dart-sdk/')) {
          mappedAsyncBody = false;
          continue;
        }
        if ((member == '<fn>' && location.endsWith('/async_patch.dart')) ||
            location.startsWith('package:stack_trace/')) {
          continue;
        }
        return null;
      }
      final mappedName = _mappedMethod(member, location);
      if (self && member == '<fn>' && mappedName != _skip) {
        mappedAsyncBody = true;
        continue;
      }
      name = mappedName;
    } else {
      continue;
    }
    if (!self) {
      // Frames above (StackTrace.current itself) are skipped; names count
      // only once this function's own frame shows up by name.
      self = name == _skip && _selfFrame.hasMatch(line);
      continue;
    }
    if (name == _skip || name == _resumed) {
      resumed = name == _resumed;
      continue;
    }
    return resumed ? null : name;
  }
  return null;
}

/// The Lucia members [store]'s class inherits (dart2js frames).
Set<String> _membersOf(Object? store) => {
  if (store is _StoreCore<Object?>) ..._storeMembers,
  if (store is AsyncStore<Object?>) ..._asyncMembers,
  if (store is Undo<Object?>) ..._undoMembers,
  if (store is Persist<Object?>) ..._persistMembers,
  // Lucia's final store classes: every member is Lucia's (Safari, Firefox).
  if (store is _InPlace<Object>) ..._inPlaceMembers,
  if (store is ListCell<Object?>) ..._listCellMembers,
  if (store is ItemsCell<Object?>) ..._itemsCellMembers,
  if (store is SetCell<Object?>) ..._setCellMembers,
  if (store is MapCell<Object?, Object?>) ..._mapCellMembers,
  if (store is Cell<Object?>) ..._cellMembers,
  if (store is QueueCell<Object?>) ..._queueCellMembers,
  if (store is Mutation<Object?>) ..._mutationMembers,
  if (store is AsyncCell<Object?>) ..._asyncCellMembers,
};

/// dart2js: the frame after an anonymous async body. Frames of
/// `_wrapJsFunctionForAsync`'s closure lead on (true); `_asyncStartSync`
/// means the body started synchronously, so its caller follows (false);
/// anything else is the event loop or a zone resuming it (null).
bool? _afterAsyncBody(String member) {
  if (member.startsWith('_wrapJsFunctionForAsync_closure.') ||
      // Safari, Firefox: the same closure's members without the class.
      member == r'$protected' ||
      member == r'call$2') {
    return true;
  }
  if (member == 'Object._asyncStartSync' || member == '_asyncStartSync') {
    return false;
  }
  return null;
}

/// A VM frame: [member] such as `CounterStore.increment.<anonymous
/// closure>`, at [location] (a `package:` or `dart:` URI).
String? _vmMethod(String member, String location) {
  if (location.startsWith('package:lucia/') ||
      location.startsWith('dart:') ||
      // Zone machinery of `Chain.capture` (as in `flutter test`).
      location.startsWith('package:stack_trace/')) {
    return _skip;
  }
  return _methodOf(member);
}

String? _methodOf(String member) {
  if (member.startsWith('new ')) return '<init>';
  final parts = member.split('.');
  if (parts.length < 2) return null;
  final type = parts[0];
  if (!_isTypeName(type)) return null;
  final method = parts[1];
  if (method.startsWith('<')) return null;
  if (method.isEmpty || method == 'new') return '<init>';
  return method;
}

bool _isTypeName(String name) {
  if (name.isEmpty) return false;
  final first = name[0];
  return first == '_' || first != first.toLowerCase();
}

/// A source-mapped dartdevc frame: [member] has no class name, so any
/// named member outside Lucia and the SDK counts; closures (`<fn>`) do not.
String? _mappedMethod(String member, String location) {
  if (location.startsWith('package:lucia/') ||
      location.startsWith('dart:') ||
      location.startsWith('dart-sdk/') ||
      location.startsWith('org-dartlang-sdk:') ||
      // Zone machinery of `Chain.capture` (as in `flutter test`).
      location.startsWith('package:stack_trace/')) {
    return _skip;
  }
  var name = member;
  var setter = false;
  if (name.startsWith('get ')) {
    name = name.substring(4);
  } else if (name.startsWith('set ')) {
    name = name.substring(4);
    setter = true;
  }
  if (name.startsWith('[') && name.endsWith(']')) {
    name = name.substring(1, name.length - 1);
  }
  if (name.isEmpty || name.startsWith('<')) return null;
  if (name == 'new' || name.contains('.')) return '<init>';
  return setter ? '$name=' : name;
}

/// A V8 frame of a dart2js or dart2wasm build: [member] as V8 prints it,
/// at [location] (a URL, never a `package:` URI). [members]: the Lucia
/// members the changed store inherits.
String? _jsMethod(String member, String location, Set<String> members) {
  if (location.contains('.wasm')) {
    // dart2wasm: the module name first, as `M.Type.method`.
    final dot = member.indexOf('.');
    return _wasmMethod(dot > 0 ? member.substring(dot + 1) : member);
  }
  return _typedMethod(member, members);
}

/// A dart2wasm function name without the module name: `Type.method`,
/// `topLevel`, `Type.method closure at <uri>`, `Type.method inner` (an async
/// body), `Type.method tear-off trampoline`, `Type.method (body)`,
/// `closure wrapper at <uri> trampoline`.
String? _wasmMethod(String member) {
  // The wrapper of any closure: whose closure it is, is not known.
  if (member.startsWith('closure wrapper')) return _resumed;
  var name = member;
  var resumed = false;
  final closure = _wasmClosure.firstMatch(name);
  if (closure != null) {
    name = name.substring(0, closure.start);
    resumed = true;
  }
  final kind = _wasmKind.firstMatch(name);
  if (kind != null) {
    if (kind[0]!.contains(' inner')) resumed = true;
    name = name.substring(0, kind.start);
  }
  return _typedMethod(name, const {}, resumed: resumed, wasm: true);
}

/// A frame named `Type.method` (dart2js in V8 and older Firefox, dart2wasm)
/// or `topLevel`: the type is the receiver's class in dart2js, the
/// declaring class in dart2wasm. [resumed]: a closure or an async body
/// (dart2wasm).
String? _typedMethod(
  String member,
  Set<String> members, {
  bool resumed = false,
  bool wasm = false,
}) {
  final lucia = resumed ? _resumed : _skip;
  final dot = member.indexOf('.');
  if (dot < 0) {
    // dart2wasm names an extension member `Extension|member`.
    final bar = member.indexOf('|');
    final owner = bar > 0 ? member.substring(0, bar) : member;
    return _luciaNames.contains(owner) ? lucia : null;
  }
  var type = member.substring(0, dot);
  var method = member.substring(dot + 1);
  if (type == 'Object') {
    // dart2js top-level function (`Object.batch`) or static member
    // (`Object.Lucia_action`).
    if (_luciaNames.contains(method)) return lucia;
    final static = _jsStatic.firstMatch(method);
    if (static == null) return null;
    if (_luciaNames.contains(static.group(1))) return lucia;
    return _jsName(static.group(2)!, static.group(1));
  }
  final closure = _jsClosure.firstMatch(type);
  if (closure != null) {
    // dart2js closure: `CounterStore_increment_closure.call$0`.
    type = closure.group(1)!;
    method = closure.group(2)!;
    if (_luciaNames.contains(type)) return _resumed;
  } else if (type.contains('closure')) {
    // A closure in a top-level function, or of an unknown shape.
    return _luciaNames.any(type.startsWith) ? _resumed : null;
  }
  if (_luciaNames.contains(_declaringType(type))) {
    return method.startsWith(r'$async$') ? _resumed : lucia;
  }
  if (!_isTypeName(type)) return null;
  final dart = _jsName(method, type);
  // dart2js: a Lucia member inherited by the app's store class.
  if (!wasm && dart != null && members.contains(dart)) return _skip;
  return dart;
}

/// A Safari or Firefox frame of a dart2js build: [member] is the bare
/// function name, without a class: `plus$0`, `get$total`, `set$value`,
/// `$set$1` (`set`), `load$body$AsyncStore`, `Counter_create` (a static
/// member), `Counter$named` (a named constructor), `call$0` (any closure),
/// `batch` (a top-level function). [members]: the Lucia members of the
/// changed store's class.
String? _bareMethod(String member, Set<String> members) {
  if (_luciaNames.contains(member)) return _skip;
  // Whose closure it is, is not known: the frame after it is not the
  // caller, unless that one is Lucia's (`batch(() => set(1))`).
  if (_bareClosure.hasMatch(member)) return _resumed;
  final static = _jsStatic.firstMatch(member);
  if (static != null) {
    if (_luciaNames.contains(static.group(1))) return _skip;
    return _jsName(static.group(2)!, static.group(1));
  }
  // dart2js names every instance member with a `$`: `plus$0`, `get$total`.
  // Without one, it is a top-level function; so is an async body without a
  // class after `$body` (`main$body`; a method's is `load$body$AsyncStore`).
  if (!member.contains(r'$') || _topLevelBody.hasMatch(member)) return null;
  final constructor = _bareConstructor.firstMatch(member);
  if (constructor != null) {
    return _luciaNames.contains(constructor.group(1)) ? _skip : '<init>';
  }
  final dart = _jsName(member, null);
  if (dart != null && members.contains(dart)) return _skip;
  return dart;
}

/// The class or mixin that declares a method of [type]: for a mixin
/// application, its last mixin (dart2wasm `_MixinApplication3&Store&_InPlace`,
/// dart2js `_ListCell_Store_ListMixin__InPlace`), else [type] itself.
String _declaringType(String type) {
  if (_luciaNames.contains(type)) return type;
  final amp = type.lastIndexOf('&');
  if (amp >= 0) return type.substring(amp + 1);
  return _lastPart.firstMatch(type)?.group(1) ?? type;
}

/// [method] as dart2js or dart2wasm names it in [type], back in Dart terms:
/// `increment$0` → `increment`, `get$total` → `total`, `set$total` →
/// `total=`, `$set$1` → `set`, `load$body$AsyncStore` → `load`,
/// `CounterStore$named$0` (a constructor body) → `<init>`. [type] is null
/// for a Safari or Firefox frame, which has no class name.
String? _jsName(String method, String? type) {
  var name = method;
  var setter = false;
  if (name.startsWith(r'get$')) {
    name = name.substring(4);
  } else if (name.startsWith(r'set$')) {
    name = name.substring(4);
    setter = true;
  }
  if (name.startsWith(r'$async$')) {
    name = name.substring(7);
  } else if (name.startsWith(r'$')) {
    name = name.substring(1); // escaped, as `$set$1` for `set`
  }
  if (type != null && (name == type || name.startsWith('$type\$'))) {
    return '<init>';
  }
  final dollar = name.length > 1 ? name.indexOf(r'$', 1) : -1;
  if (dollar > 0) name = name.substring(0, dollar);
  if (name.isEmpty || name.startsWith(r'$') || name.startsWith('<')) {
    return null;
  }
  return setter ? '$name=' : name;
}

/// [_callerName] for a recorded [trace] of a change to [store]. For
/// Lucia's own tests of the trace formats; not exported from `lucia.dart`.
String? debugCallerName(String trace, [Object? store]) =>
    _callerNameIn(trace, store);

// Hot reload of inline `Derived(() => ...)` formulas (debug builds only).
//
// The Dart VM swaps the code of functions and methods on a hot reload, but a
// closure created before the reload keeps running its old code. So after a
// reload Lucia asks the VM service, over its own debug connection, for each
// live Derived's closure, finds the same function literal in the reloaded
// source, has the VM compile that text in the closure's scope (its library,
// or the object it captured as `this`) and gives the Derived the new
// closure. State is kept: only the formula changes.
//
// A literal that reads local variables or parameters of an enclosing
// function (its own text names ones its closure captured) is not compiled
// on its own, since a
// same-named top-level variable or field would take their place: it keeps
// its old code, as does any literal when the VM service cannot be reached
// from the app (a physical device whose debug connection is held by the
// host).

import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'lambda_source.dart';

const _core = 'package:lucia/src/core.dart';

bool _running = false;
bool _again = false;
List<Object> _inUse = const [];
bool _warned = false;

/// Where each Derived's formula sits in its file, kept after a swap: the
/// new closure is compiled from an expression, so the VM no longer knows
/// the file it came from.
final Expando<_Site> _sites = Expando('lucia.inlineFormula');

final class _Site {
  _Site(this.libraryUri, this.scriptUri, this.where, this.text);
  final String libraryUri;
  final String scriptUri;
  LambdaSite where;
  String text;
  // Whether the literal is in an instance member, so it may read `this`.
  bool inInstance = false;
  // Whether the closure captured locals or parameters: its text, compiled
  // in library or instance scope, could then read a same-named top-level
  // variable or field instead. Such a literal keeps its old code.
  bool capturesLocals = false;
}

/// Reloads the inline formulas of the live Derived values that [live]
/// returns. [use] hands the list to `Derived._debugHotGet` and
/// `Derived._debugHotSwap`, which index it, for as long as the reload
/// runs; it is emptied afterwards, so it keeps no Derived alive. A reload
/// asked for while one runs waits for it and then takes its own list: the
/// running one keeps indexing the list it started with.
void reloadInlineFormulas(
  List<Object> Function() live,
  void Function(List<Object> deriveds) use,
) {
  if (_running) {
    _again = true;
    return;
  }
  final deriveds = live();
  if (deriveds.isEmpty) return;
  _running = true;
  use(_inUse = deriveds);
  unawaited(
    _reload(deriveds)
        .catchError((Object e) => _warn('inline formula reload failed: $e'))
        .whenComplete(() {
          use(_inUse = const []);
          _running = false;
          final next = _again;
          _again = false;
          if (next) reloadInlineFormulas(live, use);
        }),
  );
}

/// The Derived values the running reload indexes (empty when none runs).
/// For tests.
List<Object> debugInlineReloadDeriveds() => List.of(_inUse);

void _warn(String message) {
  if (_warned) return;
  _warned = true;
  developer.log(
    '$message. Inline Derived(() => ...) formulas keep their old code '
    'until a hot restart; a named function or a getter reloads anyway.',
    name: 'lucia',
  );
}

Future<void> _reload(List<Object> deriveds) async {
  final info = await developer.Service.getInfo();
  final uri = info.serverWebSocketUri;
  final isolateId = developer.Service.getIsolateId(Isolate.current);
  if (uri == null || isolateId == null) return;
  final _Rpc rpc;
  try {
    rpc = await _Rpc.connect(uri, isolateId);
  } on Object catch (e) {
    _warn('the VM service at $uri cannot be reached from the app ($e)');
    return;
  }
  try {
    final libraries = await rpc.libraries();
    final core = libraries[_core];
    if (core == null) return;
    for (var i = 0; i < deriveds.length; i++) {
      await _reloadOne(rpc, libraries, core, deriveds[i], i);
    }
  } finally {
    await rpc.close();
  }
}

Future<void> _reloadOne(
  _Rpc rpc,
  Map<String, String> libraries,
  String core,
  Object derived,
  int index,
) async {
  final closure = await rpc.evaluate(core, 'Derived._debugHotGet($index)');
  if (closure == null || closure['kind'] != 'Closure') return;
  var site = _sites[derived];
  if (site == null) {
    final function = closure['closureFunction'];
    if (function is! Map || function['name'] != '<anonymous closure>') {
      return; // A tear-off: the VM already runs the function's new code.
    }
    site = await _siteOf(rpc, closure, function['id'] as String);
    if (site == null) return;
    _sites[derived] = site;
  }
  if (site.capturesLocals) return;
  final library = libraries[site.libraryUri];
  if (library == null) return;
  final source = await rpc.scriptSource(library, site.scriptUri);
  if (source == null) return;
  final start = site.where.find(source);
  if (start == null) return;
  final text = lambdaAt(source, start);
  if (text == null) return;
  site.where = LambdaSite.of(source, start);
  if (text == site.text) return;
  // The object the literal reads as `this`, looked up again on every
  // reload: VM object ids are short-lived.
  final receiver = site.inInstance ? await _receiver(rpc, closure) : null;
  if (site.inInstance && receiver == null) return;
  final compiled = await rpc.evaluate(receiver ?? library, text);
  if (compiled == null || compiled['kind'] != 'Closure') return;
  final swapped = await rpc.evaluate(
    core,
    'Derived._debugHotSwap($index, f)',
    scope: {'f': compiled['id'] as String},
  );
  if (swapped?['valueAsString'] == 'true') site.text = text;
}

/// Where the closure's literal is in the code it was created from, and the
/// scope to compile its new text in.
Future<_Site?> _siteOf(
  _Rpc rpc,
  Map<String, Object?> closure,
  String functionId,
) async {
  final function = await rpc.object(functionId);
  final location = function?['location'];
  if (location is! Map) return null;
  final scriptRef = location['script'] as Map;
  final script = await rpc.object(scriptRef['id'] as String);
  final source = script?['source'];
  if (source is! String) return null;
  final libraryUri = await _libraryOf(rpc, function!);
  if (libraryUri == null) return null;
  final start = _offset(source, location['tokenPos'] as int);
  if (start == null) return null;
  final text = lambdaAt(source, start);
  if (text == null) return null;
  final site = _Site(
    libraryUri,
    scriptRef['uri'] as String,
    LambdaSite.of(source, start),
    text,
  );
  site.inInstance = await _inInstanceScope(rpc, function);
  final captured = await _captured(rpc, closure);
  if (captured == null) {
    site.capturesLocals = true;
    return site;
  }
  // In an instance member one captured value may be the receiver (`this`);
  // the rest are locals or parameters. The VM keeps one context per scope,
  // so they may be there for another closure of the same scope: the
  // literal keeps its old code only when its own text reads one of them.
  // The context does not say which value is `this` (a local or parameter
  // of the declaring class looks the same), so the text always decides.
  site.capturesLocals =
      captured.isNotEmpty &&
      await _readsLocal(
        rpc,
        function,
        scriptRef['uri'],
        source,
        start,
        text,
        bytes: location['tokenPos'] != start,
      );
  return site;
}

/// Whether [text], the literal at [start] in [source], reads a local or a
/// parameter of the member it sits in (true when that cannot be told).
Future<bool> _readsLocal(
  _Rpc rpc,
  Map<String, Object?> function,
  Object? scriptUri,
  String source,
  int start,
  String text, {
  required bool bytes,
}) async {
  // The outermost enclosing function: the member itself.
  Map<String, Object?>? member;
  var current = function;
  for (var depth = 0; depth < 32; depth++) {
    final owner = current['owner'];
    if (owner is! Map || owner['type'] != '@Function') break;
    final next = await rpc.object(owner['id'] as String);
    if (next == null) return true;
    member = current = next;
  }
  final location = member?['location'];
  if (location is! Map) return true;
  final script = location['script'];
  if (script is! Map || script['uri'] != scriptUri) return true;
  final from = _index(source, location['tokenPos'], bytes);
  final to = _index(source, location['endTokenPos'], bytes);
  if (from == null || to == null) return true;
  final end = start + text.length;
  if (from > start || to + 1 < end) return true;
  final rest =
      source.substring(from, start) +
      source.substring(end, to + 1 > source.length ? source.length : to + 1);
  return readsEnclosingLocal(text, rest);
}

/// The VM token position [tokenPos] as an index into [source]; [bytes]
/// when the VM counts UTF-8 bytes (as [_offset] found for the literal).
int? _index(String source, Object? tokenPos, bool bytes) {
  if (tokenPos is! int || tokenPos < 0) return null;
  if (!bytes) return tokenPos < source.length ? tokenPos : null;
  final encoded = utf8.encode(source);
  if (tokenPos >= encoded.length) return null;
  return utf8.decode(encoded.sublist(0, tokenPos), allowMalformed: true).length;
}

/// The values the closure's context chain holds (captured locals,
/// parameters and `this`), or null when it cannot be read.
Future<List<Object?>?> _captured(
  _Rpc rpc,
  Map<String, Object?> closure,
) async {
  final values = <Object?>[];
  var context = closure['closureContext'];
  for (var depth = 0; depth < 16; depth++) {
    if (context is! Map || context['kind'] == 'Null' || context['id'] == null) {
      return values;
    }
    final full = await rpc.object(context['id'] as String);
    if (full == null) return null;
    for (final variable in (full['variables'] as List? ?? const [])) {
      values.add(variable is Map ? variable['value'] : null);
    }
    context = full['parent'];
  }
  return null;
}

/// [tokenPos] as an index into [source]: the VM counts UTF-8 bytes in some
/// builds, so a non-ASCII file is mapped when the index misses the `(`.
int? _offset(String source, int tokenPos) {
  if (tokenPos < source.length && source.codeUnitAt(tokenPos) == 0x28) {
    return tokenPos;
  }
  final bytes = utf8.encode(source);
  if (tokenPos >= bytes.length) return null;
  final index = utf8.decode(bytes.sublist(0, tokenPos)).length;
  return index < source.length && source.codeUnitAt(index) == 0x28
      ? index
      : null;
}

/// The URI of the library that declares [function], from its owners.
Future<String?> _libraryOf(_Rpc rpc, Map<String, Object?> function) async {
  var current = function;
  for (var depth = 0; depth < 32; depth++) {
    final owner = current['owner'];
    if (owner is! Map) return null;
    switch (owner['type']) {
      case '@Library':
        return owner['uri'] as String?;
      case '@Class':
        final library = (await rpc.object(owner['id'] as String))?['library'];
        return library is Map ? library['uri'] as String? : null;
      case '@Function':
        final next = await rpc.object(owner['id'] as String);
        if (next == null) return null;
        current = next;
      default:
        return null;
    }
  }
  return null;
}

/// Whether the literal sits in an instance member (or an instance field's
/// initializer), so its text may read `this`.
Future<bool> _inInstanceScope(_Rpc rpc, Map<String, Object?> function) async {
  var current = function;
  for (var depth = 0; depth < 32; depth++) {
    final owner = current['owner'];
    if (owner is! Map) return false;
    switch (owner['type']) {
      case '@Class':
        return current['static'] != true;
      case '@Library':
        return false;
      case '@Function':
        final next = await rpc.object(owner['id'] as String);
        if (next == null) return false;
        current = next;
      default:
        return false;
    }
  }
  return false;
}

/// The object the closure captured as `this`: an instance held in its
/// context chain.
Future<String?> _receiver(_Rpc rpc, Map<String, Object?> closure) async {
  var context = closure['closureContext'];
  for (var depth = 0; depth < 16 && context is Map; depth++) {
    if (context['kind'] == 'Null' || context['id'] == null) return null;
    final full = await rpc.object(context['id'] as String);
    if (full == null) return null;
    for (final variable in (full['variables'] as List? ?? const [])) {
      final value = (variable as Map)['value'];
      if (value is Map && value['kind'] == 'PlainInstance') {
        return value['id'] as String;
      }
    }
    context = full['parent'];
  }
  return null;
}

/// A small JSON-RPC client for the VM service.
final class _Rpc {
  _Rpc._(this._socket, this._isolateId) {
    _socket.listen(
      (data) {
        final message = jsonDecode(data as String);
        if (message is! Map) return;
        _pending.remove(message['id'])?.complete(message);
      },
      onDone: () {
        for (final c in _pending.values) {
          c.complete(const {});
        }
        _pending.clear();
      },
    );
  }

  static Future<_Rpc> connect(Uri uri, String isolateId) async {
    final socket = await WebSocket.connect(
      uri.toString(),
    ).timeout(const Duration(seconds: 3));
    return _Rpc._(socket, isolateId);
  }

  final WebSocket _socket;
  final String _isolateId;
  final Map<int, Completer<Map<Object?, Object?>>> _pending = {};
  int _next = 0;

  Future<Map<String, Object?>?> _call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final id = ++_next;
    final reply = Completer<Map<Object?, Object?>>();
    _pending[id] = reply;
    _socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': {'isolateId': _isolateId, ...params},
      }),
    );
    final message = await reply.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => const {},
    );
    final result = message['result'];
    return result is Map ? result.cast<String, Object?>() : null;
  }

  /// The isolate's libraries, by URI, as object ids.
  Future<Map<String, String>> libraries() async {
    final isolate = await _call('getIsolate');
    return {
      for (final library in (isolate?['libraries'] as List? ?? const []))
        (library as Map)['uri'] as String: library['id'] as String,
    };
  }

  Future<Map<String, Object?>?> object(String id) =>
      _call('getObject', {'objectId': id});

  /// The current source of the script [scriptUri] of [libraryId].
  Future<String?> scriptSource(String libraryId, String scriptUri) async {
    final library = await object(libraryId);
    for (final script in (library?['scripts'] as List? ?? const [])) {
      if ((script as Map)['uri'] == scriptUri) {
        final full = await object(script['id'] as String);
        final source = full?['source'];
        return source is String ? source : null;
      }
    }
    return null;
  }

  /// Evaluates [expression] in the scope of [targetId] (a library or an
  /// instance); null when it does not compile or throws.
  Future<Map<String, Object?>?> evaluate(
    String targetId,
    String expression, {
    Map<String, String>? scope,
  }) async {
    final result = await _call('evaluate', {
      'targetId': targetId,
      'expression': expression,
      'scope': ?scope,
    });
    if (result == null || result['type'] == '@Error') return null;
    return result;
  }

  Future<void> close() => _socket.close();
}

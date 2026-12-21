import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_lucia/flutter_lucia.dart';

/// Keeps settings and the session in the browser's localStorage.
Future<void> setUpDevice() async {
  Lucia.storage = LocalStorage();
}

final class LocalStorage implements LuciaStorage {
  JSObject get _store => globalContext['localStorage']! as JSObject;

  @override
  Object? read(String key) {
    final text = _store
        .callMethod<JSString?>('getItem'.toJS, 'lucia.$key'.toJS)
        ?.toDart;
    return text == null ? null : jsonDecode(text);
  }

  @override
  Future<void> write(String key, Object? value) async =>
      _store.callMethod<JSAny?>(
        'setItem'.toJS,
        'lucia.$key'.toJS,
        jsonEncode(value).toJS,
      );

  @override
  Future<void> delete(String key) async =>
      _store.callMethod<JSAny?>('removeItem'.toJS, 'lucia.$key'.toJS);
}

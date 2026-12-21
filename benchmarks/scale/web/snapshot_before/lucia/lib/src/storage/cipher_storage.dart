import 'dart:convert';

import '../core.dart';

/// Turns text into unreadable text and back: the one piece you bring to
/// encrypt saved state (see [CipherStorage]).
///
/// Dart's SDK has no AES (or any other real cipher), and Lucia adds no
/// packages, so Lucia ships **no** implementation: a made-up cipher would
/// only look safe. Wrap a real one (AES-GCM from `package:cryptography`,
/// `package:encrypt`, or the platform's keystore) in a class like this:
///
/// ```dart
/// final class MyCipher implements StorageCipher {
///   MyCipher(this._aes); // your AES-GCM object, key kept in secure storage
///   final Aes _aes;
///   @override String encrypt(String plain) => base64.encode(_aes.seal(utf8.encode(plain)));
///   @override String decrypt(String sealed) => utf8.decode(_aes.open(base64.decode(sealed)));
/// }
/// ```
///
/// Use an authenticated mode (AES-GCM, ChaCha20-Poly1305): then a changed
/// or wrong-key value makes [decrypt] throw, and [CipherStorage] ignores it
/// instead of reading garbage.
abstract interface class StorageCipher {
  /// Encrypts [plain]. The result must be text (base64, say) that a JSON
  /// file or `localStorage` can hold.
  String encrypt(String plain);

  /// Reverses [encrypt]. Throws when [sealed] is damaged, was changed, or
  /// was made with another key.
  String decrypt(String sealed);
}

/// A [LuciaStorage] that encrypts every value with a [StorageCipher]
/// before it reaches the [inner] storage (FEATURE_PARITY row 97): tokens
/// and personal data are then unreadable in the file or in `localStorage`.
///
/// ```dart
/// Lucia.storage = CipherStorage(
///   inner: await FileStorage.open(directory),
///   cipher: MyCipher(key), // you provide the cipher: see StorageCipher
/// );
/// ```
///
/// What is encrypted: each value (the whole saved state of a store). What
/// is not: the keys (`persistKey`), and the fact that a value exists. Each
/// value also carries its key inside the encrypted text, so a value copied
/// under another key is refused.
///
/// A value that cannot be read (wrong key, damaged, changed) is treated as
/// not saved: [read] returns null and tells [onError]. Values saved before
/// encryption was turned on are plain JSON; they are ignored too, unless
/// [acceptPlain] is true (use it for one release to move an app over: the
/// plain value is read, and the next save encrypts it).
final class CipherStorage implements LuciaStorage {
  /// Wraps [inner], encrypting with [cipher].
  const CipherStorage({
    required this.inner,
    required this.cipher,
    this.acceptPlain = false,
    this.onError,
  });

  /// Where the encrypted values are kept.
  final LuciaStorage inner;

  /// Does the encrypting. You provide it.
  final StorageCipher cipher;

  /// Whether a value in [inner] that is not encrypted is read as it is.
  final bool acceptPlain;

  /// Called with the key and the error when a value cannot be read.
  final void Function(String key, Object error)? onError;

  @override
  Object? read(String key) {
    final raw = inner.read(key);
    if (raw == null) return null;
    if (raw is! String) return acceptPlain ? raw : null;
    try {
      final box = jsonDecode(cipher.decrypt(raw));
      if (box is! Map || box['k'] != key) {
        throw FormatException('value was saved under another key', box);
      }
      return box['v'];
    } catch (error) {
      onError?.call(key, error);
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value) {
    final String sealed;
    try {
      sealed = cipher.encrypt(jsonEncode({'k': key, 'v': value}));
    } catch (error, stackTrace) {
      return Future<void>.error(error, stackTrace);
    }
    return inner.write(key, sealed);
  }

  @override
  Future<void> delete(String key) => inner.delete(key);
}

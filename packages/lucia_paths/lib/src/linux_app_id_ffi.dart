import 'dart:convert';
import 'dart:ffi';

/// The id of the running GTK application (`g_application_get_default()`),
/// or null when the process has none. Flutter's Linux runner links GTK, so
/// GIO's functions are found in the process itself.
String? applicationId() {
  try {
    final process = DynamicLibrary.process();
    final getDefault = process
        .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
          'g_application_get_default',
        );
    final app = getDefault();
    if (app == nullptr) return null;
    final getId = process
        .lookupFunction<
          Pointer<Uint8> Function(Pointer<Void>),
          Pointer<Uint8> Function(Pointer<Void>)
        >('g_application_get_application_id');
    final id = getId(app);
    if (id == nullptr) return null;
    var length = 0;
    while (id[length] != 0) {
      length++;
    }
    return utf8.decode(id.asTypedList(length));
  } on ArgumentError {
    // GIO is not loaded in this process (not a GTK app).
    return null;
  }
}

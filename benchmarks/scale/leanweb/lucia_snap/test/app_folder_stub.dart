// The web stand-in for app_folder_io.dart (see app_folder_shim.dart).
String appDataFolder({
  Map<String, String>? environment,
  String? systemTemp,
  String? executable,
  Uri? script,
  String? os,
}) => throw UnsupportedError('app folders are VM-only');

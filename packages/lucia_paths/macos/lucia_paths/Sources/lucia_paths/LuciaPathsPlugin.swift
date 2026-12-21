#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif
import Foundation

/// Gives Lucia the app's own folders: Application Support for app data and
/// Caches for cache, created if missing.
public class LuciaPathsPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      // Background task queue: creating a folder touches the disk.
      let messenger = registrar.messenger()
      let channel = FlutterMethodChannel(
        name: "dev.lucia/paths",
        binaryMessenger: messenger,
        codec: FlutterStandardMethodCodec.sharedInstance(),
        taskQueue: messenger.makeBackgroundTaskQueue?())
    #else
      // The macOS engine does not support background task queues (its
      // relay answers the selector, then the engine throws), so calls run
      // on the main thread; they only resolve and create two folders.
      let channel = FlutterMethodChannel(
        name: "dev.lucia/paths", binaryMessenger: registrar.messenger)
    #endif
    registrar.addMethodCallDelegate(LuciaPathsPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let kind: FileManager.SearchPathDirectory
    switch call.method {
    case "appDataDirectory": kind = .applicationSupportDirectory
    case "cacheDirectory": kind = .cachesDirectory
    default:
      result(FlutterMethodNotImplemented)
      return
    }
    do {
      result(try LuciaPathsPlugin.folder(kind).path)
    } catch {
      result(
        FlutterError(
          code: "lucia_paths_failed",
          message: "Could not open the folder for \(call.method): \(error.localizedDescription)",
          details: nil))
    }
  }

  /// The user-domain folder of [kind], created if missing.
  static func folder(_ kind: FileManager.SearchPathDirectory) throws -> URL {
    let manager = FileManager.default
    var url = try manager.url(
      for: kind, in: .userDomainMask, appropriateFor: nil, create: true)
    #if os(macOS)
      // Inside the App Sandbox the folder is already in the app's own
      // container. Outside it, ~/Library/Application Support and
      // ~/Library/Caches are shared by all of the user's apps, so the app
      // gets a subfolder named after its bundle id.
      let sandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
      if !sandboxed {
        let name = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        url.appendPathComponent(name, isDirectory: true)
        try manager.createDirectory(at: url, withIntermediateDirectories: true)
      }
    #endif
    return url
  }
}

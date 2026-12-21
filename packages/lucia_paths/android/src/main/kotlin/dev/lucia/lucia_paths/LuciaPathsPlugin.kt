package dev.lucia.lucia_paths

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

/**
 * Gives Lucia the app's own folders: Context.getFilesDir() for app data and
 * Context.getCacheDir() for cache. Calls run on a background task queue, as
 * the first call may touch the disk.
 */
class LuciaPathsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        val messenger = binding.binaryMessenger
        channel = MethodChannel(
            messenger,
            CHANNEL,
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = context
        if (context == null) {
            result.error(ERROR, "lucia_paths is not attached to an engine", null)
            return
        }
        val folder: File? = when (call.method) {
            "appDataDirectory" -> context.filesDir
            "cacheDirectory" -> context.cacheDir
            else -> {
                result.notImplemented()
                return
            }
        }
        if (folder == null) {
            result.error(ERROR, "Android gave no folder for ${call.method}", null)
            return
        }
        if (!folder.isDirectory && !folder.mkdirs() && !folder.isDirectory) {
            result.error(ERROR, "Could not create ${folder.path}", null)
            return
        }
        result.success(folder.absolutePath)
    }

    private companion object {
        const val CHANNEL = "dev.lucia/paths"
        const val ERROR = "lucia_paths_failed"
    }
}

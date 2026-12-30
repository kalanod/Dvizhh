package app.dvizzh.dvizzh_app

import android.app.Activity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal interface UpdateInstaller {
    fun install(activity: Activity, call: MethodCall, result: MethodChannel.Result)
}

class MainActivity : FlutterActivity() {
    private var updates: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val installer = application as? UpdateInstaller
        updates = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dvizzh/updates").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "info" -> {
                        val directory = File(cacheDir, "updates")
                        if (installer != null) directory.mkdirs()
                        result.success(
                            mapOf(
                                "version" to BuildConfig.VERSION_NAME,
                                "build" to BuildConfig.VERSION_CODE,
                                "flavor" to BuildConfig.FLAVOR,
                                "directory" to directory.absolutePath,
                                "canInstall" to (installer != null),
                            ),
                        )
                    }
                    "install" -> installer?.install(this@MainActivity, call, result)
                        ?: result.notImplemented()
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        updates?.setMethodCallHandler(null)
        updates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

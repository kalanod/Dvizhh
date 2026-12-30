package app.dvizzh.dvizzh_app

import android.app.Activity
import android.app.Application
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

class UpdateFileProvider : FileProvider()

// This application class and its manifest exist only in the directRelease variant.
class DirectApplication : Application(), UpdateInstaller {
    private val verifier = Executors.newSingleThreadExecutor()
    private var verifying = false

    override fun install(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        if (verifying) {
            result.error("busy", "Verification already in progress", null)
            return
        }
        val args = call.arguments as? Map<*, *>
        val build = (args?.get("build") as? Number)?.toLong()
        val size = (args?.get("size") as? Number)?.toLong()
        val hash = args?.get("sha256") as? String
        if (build == null || build <= BuildConfig.VERSION_CODE || size == null || size <= 0 ||
            hash == null || !hash.matches(Regex("[0-9a-fA-F]{64}"))
        ) {
            result.error("invalid_apk", "Invalid update metadata", null)
            return
        }

        val file = File(cacheDir, "updates/update.apk")
        verifying = true
        verifier.execute {
            val valid = runCatching { verify(file, size, hash, build) }.getOrDefault(false)
            activity.runOnUiThread {
                verifying = false
                if (!valid) {
                    result.error("invalid_apk", "Update verification failed", null)
                } else if (activity.isFinishing || activity.isDestroyed) {
                    result.error("installer_unavailable", "Activity closed", null)
                } else {
                    try {
                        result.success(openInstaller(activity, file))
                    } catch (_: RuntimeException) {
                        result.error("installer_unavailable", "Could not open installer", null)
                    }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun verify(file: File, size: Long, hash: String, build: Long): Boolean {
        if (!file.isFile || file.length() != size) return false
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        if (!actual.equals(hash, ignoreCase = true)) return false

        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val archive = packageManager.getPackageArchiveInfo(file.absolutePath, flags) ?: return false
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archive.longVersionCode
        } else {
            archive.versionCode.toLong()
        }
        if (archive.packageName != packageName || code != build) return false
        val installed = packageManager.getPackageInfo(packageName, flags)
        val signers = installed.currentSigners()
        return signers.isNotEmpty() && signers == archive.currentSigners()
    }

    @Suppress("DEPRECATION")
    private fun PackageInfo.currentSigners(): Set<Signature> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            signingInfo?.apkContentsSigners?.toSet().orEmpty()
        } else {
            signatures?.toSet().orEmpty()
        }

    private fun openInstaller(activity: Activity, file: File): String {
        if (!packageManager.canRequestPackageInstalls()) {
            activity.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")),
            )
            return "permission"
        }
        val apk = FileProvider.getUriForFile(this, "$packageName.updates", file)
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(apk, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
        return "started"
    }
}

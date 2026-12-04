package sd.safeer.driver

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FlutterFragmentActivity: the fingerprint and face prompt (local_auth) needs a FragmentActivity (D113).
// D126: "safeer/update" gives the in-app updater a private download folder and opens Android's
// installer for a downloaded, checksum-verified APK (installed over this app, same signing key).
// D130: "safeer/sound" plays the scan result tone: ok = one short beep, check = two beeps, bad = long low alert.
class MainActivity : FlutterFragmentActivity() {
    private var tones: ToneGenerator? = null
    private var notificationRequest: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, results)
        if (requestCode == 913) {
            notificationRequest?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED && notificationsEnabled())
            notificationRequest = null
        }
    }

    private fun notificationsEnabled() = getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    override fun onDestroy() {
        tones?.release()
        tones = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeer/location").setMethodCallHandler { call, result ->
            when {
                call.method != "notificationPermission" -> result.notImplemented()
                notificationsEnabled() -> result.success(true)
                Build.VERSION.SDK_INT < 33 || notificationRequest != null -> result.success(false)
                else -> {
                    notificationRequest = result
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 913)
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeer/sound").setMethodCallHandler { call, result ->
            try {
                val gen = tones ?: ToneGenerator(AudioManager.STREAM_MUSIC, 100).also { tones = it }
                when (call.arguments as? String) {
                    "ok" -> gen.startTone(ToneGenerator.TONE_PROP_BEEP, 150)
                    "check" -> gen.startTone(ToneGenerator.TONE_PROP_BEEP2, 400)
                    else -> gen.startTone(ToneGenerator.TONE_CDMA_ABBR_ALERT, 600)
                }
            } catch (e: RuntimeException) {
            }
            result.success(null)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeer/update").setMethodCallHandler { call, result ->
            val folder = File(cacheDir, "updates")
            when (call.method) {
                "folder" -> result.success(folder.absolutePath)
                "install" -> {
                    val file = File(call.argument<String>("path") ?: "")
                    if (!file.exists() || file.parentFile?.canonicalPath != folder.canonicalPath) {
                        result.success("failed")
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success("permission")
                    } else {
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success("started")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}

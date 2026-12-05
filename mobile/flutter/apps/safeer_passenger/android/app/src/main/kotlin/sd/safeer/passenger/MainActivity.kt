package sd.safeer.passenger

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import java.io.ByteArrayOutputStream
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
class MainActivity : FlutterFragmentActivity() {
    private val proofRequest = 8462
    private val proofLimit = 8 * 1024 * 1024
    private val proofTypes = arrayOf("image/jpeg", "image/png", "image/webp", "application/pdf")
    private var proofResult: MethodChannel.Result? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != proofRequest) return
        val result = proofResult ?: return
        proofResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri?.scheme != "content") {
            result.success(null)
            return
        }
        Thread {
            try {
                val type = contentResolver.getType(uri)
                require(type in proofTypes)
                val output = ByteArrayOutputStream()
                contentResolver.openInputStream(uri)?.use { input ->
                    val buffer = ByteArray(16384)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        require(output.size() + count <= proofLimit)
                        output.write(buffer, 0, count)
                    }
                }
                require(output.size() > 0)
                runOnUiThread { result.success(mapOf("type" to type, "data" to output.toByteArray())) }
            } catch (_: Exception) {
                runOnUiThread { result.error("INVALID_PROOF", null, null) }
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safeer/payment-proof").setMethodCallHandler { call, result ->
            if (call.method != "pick") {
                result.notImplemented()
            } else if (proofResult != null) {
                result.error("PICKER_BUSY", null, null)
            } else {
                val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES, proofTypes)
                proofResult = result
                try {
                    startActivityForResult(picker, proofRequest)
                } catch (_: ActivityNotFoundException) {
                    proofResult = null
                    result.error("PICKER_UNAVAILABLE", null, null)
                }
            }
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

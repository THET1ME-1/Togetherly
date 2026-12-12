package com.togetherly.love

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Открыть файл из чата системным приложением (скрепка, 12.12.2026).
 *
 * Своим каналом, а не плагином: готовый open_filex тащит в манифест
 * READ_MEDIA_IMAGES/VIDEO/AUDIO, а за первые два Play уже блокировал 1.43.
 * Файл лежит в кэше приложения (`cache/chat_files/`), чужое приложение
 * получает доступ только к нему и только на чтение — через свой поставщик.
 */
class ChatFileOpener(private val activity: () -> Activity?) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "love_app/chat_file"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // «В роуминге» для автозагрузки чата: разрешений не требует.
        if (call.method == "roaming") {
            val host = activity() ?: return result.success(false)
            val tm = host.getSystemService(android.content.Context.TELEPHONY_SERVICE)
                as? android.telephony.TelephonyManager
            return result.success(try { tm?.isNetworkRoaming == true } catch (_: Exception) { false })
        }
        if (call.method != "open") return result.notImplemented()
        val path = call.argument<String>("path") ?: return result.error("ARGS", "path", null)
        val host = activity() ?: return result.success("no_activity")
        val file = File(path)
        if (!file.exists()) return result.success("missing")
        val dir = File(host.cacheDir, "chat_files").canonicalPath
        if (!file.canonicalPath.startsWith(dir)) return result.error("ARGS", "outside", null)
        val uri = FileProvider.getUriForFile(host, "${host.packageName}.chatfiles", file)
        val mime = call.argument<String>("mime")?.takeIf { it.isNotBlank() }
            ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
            ?: "*/*"
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            host.startActivity(Intent.createChooser(intent, null).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            result.success("ok")
        } catch (_: ActivityNotFoundException) {
            result.success("no_app")
        }
    }
}

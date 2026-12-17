package com.togetherly.love.notif

import java.security.MessageDigest
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Подпись входа из нативного кода (17.12.2026): вход ключом восстановления
 * после переноса на новый телефон (`RestoreBackupAgent`) идёт без Flutter.
 * Правило то же, что `lib/services/network/auth_signer.dart` и
 * `pocketbase/pb_hooks/auth_sign.js`:
 * HMAC-SHA256 (hex) от «2\nвремя\nМЕТОД\nпуть\nsha256(тело)\nsha256(Authorization)».
 * Ключ — `BuildConfig.TG_SIGN_KEY` из `--dart-define=TG_SIGN_KEY` сборки;
 * без него ничего не подписывается.
 */
object AuthSign {
    private const val VERSION = "2"

    /** Запросы, выдающие сессию: те же, что `authKind` на сервере. */
    private val PATHS = setOf(
        "/api/collections/users/auth-with-password",
        "/api/collections/users/auth-with-oauth2",
        "/api/collections/users/auth-refresh",
        "/api/collections/users/records",
        "/api/google/native",
        "/api/apple/native",
        "/api/restore-key/login",
        "/api/auth/partner-reset/complete",
    )

    fun signs(method: String, path: String) = method == "POST" && path in PATHS

    private fun hex(bytes: ByteArray) = bytes.joinToString("") { "%02x".format(it) }

    private fun sha256(bytes: ByteArray) = hex(MessageDigest.getInstance("SHA-256").digest(bytes))

    fun signature(key: String, ts: Long, method: String, path: String, body: ByteArray, authorization: String): String {
        val message = "$VERSION\n$ts\n$method\n$path\n${sha256(body)}\n${sha256(authorization.toByteArray(Charsets.UTF_8))}"
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(key.toByteArray(Charsets.UTF_8), "HmacSHA256"))
        return hex(mac.doFinal(message.toByteArray(Charsets.UTF_8)))
    }

    /** Заголовки подписи; пусто — запрос не вход или ключа нет. */
    fun headers(
        key: String,
        method: String,
        path: String,
        body: ByteArray,
        authorization: String,
        build: String,
        nowMs: Long = System.currentTimeMillis(),
    ): Map<String, String> {
        if (key.isEmpty() || !signs(method, path)) return emptyMap()
        return mapOf(
            "X-TG-Sv" to VERSION,
            "X-TG-Ts" to nowMs.toString(),
            "X-TG-Sig" to signature(key, nowMs, method, path, body, authorization),
            "X-TG-App" to "android",
            "X-TG-Build" to build,
        )
    }
}

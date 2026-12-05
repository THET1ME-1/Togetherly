package com.togetherly.love.restore

import org.json.JSONObject

/**
 * Сессия PocketBase в том виде, в каком её хранит приложение: строка
 * `{"token", "model"}` под ключом `flutter.pb_auth` (Dart `AsyncAuthStore`
 * пакета pocketbase, её же читает `NotifNet`).
 */
object RestoreAuthJson {
    /** Ответ `/api/restore-key/login` → строка сессии, или null. */
    fun fromLogin(answer: String): String? = try {
        val json = JSONObject(answer)
        val token = json.optString("token", "")
        val record = json.optJSONObject("record")
        if (token.isEmpty() || record == null || record.optString("id", "").isEmpty()) null
        else JSONObject().put("token", token).put("model", record).toString()
    } catch (_: Exception) {
        null
    }

    /** Номер ключа из ответа телефона (поле `id`). */
    fun credIdOf(phoneAnswer: String): String = try {
        JSONObject(phoneAnswer).optString("id", "")
    } catch (_: Exception) {
        ""
    }

    fun uidOf(session: String): String = try {
        JSONObject(session).getJSONObject("model").optString("id", "")
    } catch (_: Exception) {
        ""
    }
}

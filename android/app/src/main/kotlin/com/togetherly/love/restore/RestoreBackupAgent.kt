package com.togetherly.love.restore

import android.app.backup.BackupAgent
import android.app.backup.BackupDataInput
import android.app.backup.BackupDataOutput
import android.content.Context
import android.os.ParcelFileDescriptor
import android.util.Log
import com.togetherly.love.notif.NotifNet
import org.json.JSONObject

/**
 * Вход ключом восстановления сразу после переноса данных на новый телефон,
 * ещё до первого запуска приложения (Restore Credentials, уровень 1 по
 * документации Google).
 *
 * Резервная копия обычная, автоматическая: `android:fullBackupOnly="true"` в
 * манифесте, правила `backup_rules.xml` / `data_extraction_rules.xml` прежние
 * (сессия и `offline/` в копию не идут). Агент нужен только ради
 * [onRestoreFinished]: там он берёт ключ, получает у сервера токен и кладёт
 * его в `flutter.pb_auth`, как это делает приложение. Метка
 * `flutter.restore_adopt` говорит приложению заполнить профиль из записи
 * входа. Не вышло — ничего страшного: приложение попробует при запуске само
 * (`lib/services/restore_key_service.dart`).
 */
class RestoreBackupAgent : BackupAgent() {
    companion object {
        private const val TAG = "RestoreAgent"
        private const val PREFS = "FlutterSharedPreferences"
        private const val BUDGET_MS = 20_000L
    }

    // Резервная копия только полная, по правилам: «ключ — значение» не используем.
    override fun onBackup(oldState: ParcelFileDescriptor?, data: BackupDataOutput?, newState: ParcelFileDescriptor) {}
    override fun onRestore(data: BackupDataInput?, appVersionCode: Int, newState: ParcelFileDescriptor?) {}

    override fun onRestoreFinished() {
        super.onRestoreFinished()
        val ctx = applicationContext ?: this
        // Сеть — не на потоке вызова: он может оказаться главным.
        val worker = Thread { signIn(ctx) }
        worker.start()
        worker.join(BUDGET_MS)
    }

    private fun signIn(ctx: Context) {
        try {
            val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (!prefs.getString("flutter.pb_auth", null).isNullOrEmpty()) return
            if (RestoreMarker.read(ctx) != null) return
            val options = NotifNet.call(ctx, "POST", "/api/restore-key/login-options", JSONObject(), auth = false, budgetMs = 6_000)
            if (!options.ok) {
                Log.i(TAG, "параметры входа: ${options.code}")
                return
            }
            val signed = RestoreKeyClient.get(ctx, options.text(), timeoutMs = 8_000)
            val answer = signed.value
            if (answer == null) {
                Log.i(TAG, "ключа нет: ${signed.error}")
                return
            }
            val login = NotifNet.call(
                ctx, "POST", "/api/restore-key/login", JSONObject().put("response", answer),
                auth = false, budgetMs = 6_000, idempotent = false,
            )
            val session = if (login.ok) RestoreAuthJson.fromLogin(login.text()) else null
            if (session == null) {
                Log.i(TAG, "вход ключом: ${login.code}")
                return
            }
            prefs.edit()
                .putString("flutter.pb_auth", session)
                .putBoolean("flutter.restore_adopt", true)
                .commit()
            RestoreMarker.write(ctx, RestoreAuthJson.uidOf(session), RestoreAuthJson.credIdOf(answer))
            Log.i(TAG, "вход восстановлен")
        } catch (e: Exception) {
            Log.w(TAG, "вход ключом не вышел: ${e.javaClass.simpleName}")
        }
    }
}

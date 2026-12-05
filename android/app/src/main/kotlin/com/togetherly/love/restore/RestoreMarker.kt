package com.togetherly.love.restore

import android.content.Context
import org.json.JSONObject
import java.io.File

/**
 * Отметка «ключ восстановления создан для аккаунта uid, номер ключа credId».
 *
 * Файл лежит в `noBackupFilesDir`: эта папка не попадает в резервную копию.
 * На новом телефоне отметки нет, и это сигнал попробовать войти ключом. Будь
 * отметка в SharedPreferences, она приехала бы с копией, и новый телефон решил
 * бы, что всё уже сделано.
 */
object RestoreMarker {
    const val NAME = "restore_key.json"

    data class Mark(val uid: String, val credId: String) {
        fun isFor(account: String): Boolean = uid == account
    }

    fun folder(ctx: Context): File = ctx.noBackupFilesDir

    fun read(ctx: Context): Mark? = read(folder(ctx))
    fun write(ctx: Context, uid: String, credId: String) = write(folder(ctx), uid, credId)
    fun delete(ctx: Context) = delete(folder(ctx))

    fun read(dir: File): Mark? = try {
        val json = JSONObject(File(dir, NAME).readText())
        val uid = json.optString("uid", "")
        if (uid.isEmpty()) null else Mark(uid, json.optString("credId", ""))
    } catch (_: Exception) {
        null
    }

    fun write(dir: File, uid: String, credId: String) {
        dir.mkdirs()
        val tmp = File(dir, "$NAME.tmp")
        tmp.writeText(JSONObject().put("uid", uid).put("credId", credId).toString())
        // Переименование целиком: оборванная запись не оставит полфайла.
        if (!tmp.renameTo(File(dir, NAME))) {
            File(dir, NAME).writeText(tmp.readText())
            tmp.delete()
        }
    }

    fun delete(dir: File) {
        File(dir, NAME).delete()
    }
}

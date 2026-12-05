package com.togetherly.love.restore

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/**
 * Отметка «ключ восстановления создан для аккаунта X». Лежит в папке, которая
 * не уезжает в резервную копию: на новом телефоне её быть не должно, иначе
 * приложение решит, что ключ уже есть, и не попробует войти им.
 */
class RestoreMarkerTest {
    private fun dir(): File = Files.createTempDirectory("restore-marker").toFile()

    @Test
    fun writeThenReadGivesSameAccount() {
        val d = dir()
        RestoreMarker.write(d, "rsle4cqiwbsnzwd", "XBReHcd_29tpt7XjKd9Xtw")
        assertEquals(RestoreMarker.Mark("rsle4cqiwbsnzwd", "XBReHcd_29tpt7XjKd9Xtw"), RestoreMarker.read(d))
    }

    @Test
    fun emptyFolderHasNoMark() {
        assertNull(RestoreMarker.read(dir()))
    }

    @Test
    fun deleteRemovesTheMark() {
        val d = dir()
        RestoreMarker.write(d, "rsle4cqiwbsnzwd", "cred")
        RestoreMarker.delete(d)
        assertNull(RestoreMarker.read(d))
        assertFalse(File(d, RestoreMarker.NAME).exists())
    }

    @Test
    fun rewriteForOtherAccountReplacesOldOne() {
        val d = dir()
        RestoreMarker.write(d, "rsle4cqiwbsnzwd", "a")
        RestoreMarker.write(d, "um4wxw8bty59k87", "b")
        val mark = RestoreMarker.read(d)!!
        assertEquals("um4wxw8bty59k87", mark.uid)
        assertEquals("b", mark.credId)
        assertFalse(mark.isFor("rsle4cqiwbsnzwd"))
        assertTrue(mark.isFor("um4wxw8bty59k87"))
    }

    @Test
    fun brokenFileCountsAsNoMark() {
        val d = dir()
        File(d, RestoreMarker.NAME).writeText("{не json")
        assertNull(RestoreMarker.read(d))
        File(d, RestoreMarker.NAME).writeText("""{"uid":"","credId":"x"}""")
        assertNull(RestoreMarker.read(d))
    }

    @Test
    fun markLivesInNoBackupFolder() {
        // На JVM нет Context: сверяем исходник — папка только noBackupFilesDir.
        var root: File? = File(System.getProperty("user.dir")).absoluteFile
        while (root != null && !File(root, "pubspec.yaml").exists()) root = root.parentFile
        val src = File(root, "android/app/src/main/kotlin/com/togetherly/love/restore/RestoreMarker.kt").readText()
        assertTrue(src.contains("noBackupFilesDir"))
        assertFalse(Regex("""\bfilesDir\b""").containsMatchIn(src.replace("noBackupFilesDir", "")))
        assertEquals("restore_key.json", RestoreMarker.NAME)
    }
}

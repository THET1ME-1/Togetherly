package com.togetherly.love.restore

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Сессия, которую агент резервной копии кладёт в `flutter.pb_auth`, обязана
 * читаться так же, как записанная приложением: Dart `AsyncAuthStore` пишет
 * `{"token", "model"}` (пакет pocketbase), `NotifNet` читает те же поля.
 */
class RestoreAuthJsonTest {
    private val login = """
        {"token":"eyJhbGciOi.abc.def",
         "record":{"id":"rsle4cqiwbsnzwd","collectionId":"_pb_users_auth_","collectionName":"users",
                   "email":"a@example.com","display_name":"Аня","gender":"female","verified":true}}
    """.trimIndent()

    @Test
    fun loginAnswerBecomesStoredSession() {
        val stored = JSONObject(RestoreAuthJson.fromLogin(login)!!)
        assertEquals("eyJhbGciOi.abc.def", stored.getString("token"))
        val model = stored.getJSONObject("model")
        assertEquals("rsle4cqiwbsnzwd", model.getString("id"))
        assertEquals("users", model.getString("collectionName"))
        assertEquals("Аня", model.getString("display_name"))
        assertEquals(setOf("token", "model"), stored.keys().asSequence().toSet())
    }

    @Test
    fun answerWithoutTokenOrRecordGivesNothing() {
        assertNull(RestoreAuthJson.fromLogin("""{"record":{"id":"x"}}"""))
        assertNull(RestoreAuthJson.fromLogin("""{"token":"t"}"""))
        assertNull(RestoreAuthJson.fromLogin("""{"token":"","record":{"id":"x"}}"""))
        assertNull(RestoreAuthJson.fromLogin("""{"token":"t","record":{"id":""}}"""))
        assertNull(RestoreAuthJson.fromLogin("не json"))
    }

    @Test
    fun credIdComesFromPhoneAnswer() {
        assertEquals("XBReHcd_29tpt7XjKd9Xtw", RestoreAuthJson.credIdOf("""{"id":"XBReHcd_29tpt7XjKd9Xtw","rawId":"x"}"""))
        assertEquals("", RestoreAuthJson.credIdOf("мусор"))
    }
}

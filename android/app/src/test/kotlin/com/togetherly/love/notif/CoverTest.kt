package com.togetherly.love.notif

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Разбор обложки «А». Примеры — `test/fixtures/push_cover_cases.json`,
 * их собирает сервер (`make_push_cover_fixtures.py`).
 *
 * Запуск: `./gradlew :app:testDebugUnitTest --tests 'com.togetherly.love.notif.*'`
 */
class CoverTest {
    private val root: File by lazy {
        var dir: File? = File(System.getProperty("user.dir")).absoluteFile
        while (dir != null && !File(dir, "pubspec.yaml").exists()) dir = dir.parentFile
        requireNotNull(dir) { "не нашёл корень репозитория" }
    }

    private fun cases(): List<JSONObject> {
        val raw = File(root, "test/fixtures/push_cover_cases.json").readText()
        val arr = JSONObject(raw).getJSONArray("cases")
        return (0 until arr.length()).map { arr.getJSONObject(it) }
    }

    @Test
    fun каждый_пример_сервера_разбирается() {
        val all = cases()
        assertTrue(all.size >= 20)
        for (c in all) {
            val cover = CoverParser.parse(c.getJSONObject("cover").toString())
            assertNotNull(c.getString("kind"), cover)
            cover!!
            // Вид обложки — как у сервера (смена пароля хозяину — свой вид).
            assertEquals(c.getJSONObject("cover").getString("kind"), cover.kind)
            assertTrue(cover.kind, cover.title.isNotEmpty() || cover.kicker.isNotEmpty())
            assertTrue(cover.link, cover.link.startsWith("loveapp://open/"))
            assertTrue(cover.kind, Tones.known(cover.tone))
            for (a in cover.actions) {
                assertTrue("${cover.kind}/${a.id}", a.native || a.link.startsWith("loveapp://open/"))
            }
        }
    }

    @Test
    fun уведомления_приложения_с_иконкой_и_большой_картинкой() {
        val evening = cases().first { it.getString("kind") == "evening" }
        val cover = CoverParser.parse(evening.getJSONObject("cover").toString())!!
        assertTrue(cover.art.app)
        assertTrue(cover.fromApp)
        // Ту в вечернем пуше — занятие с виджета («отдыхает», «в недоумении»…):
        // картинка покадровая, `art_act_<занятие>/still_<занятие>.png`.
        val big = cover.artBig!!.url
        assertTrue(big, Regex("/art_act_([a-z_]+)/still_\\1\\.png$").containsMatchIn(big))
        assertEquals(listOf("loveapp://open/mood", "loveapp://open/task"), cover.actions.map { it.link })
    }

    @Test
    fun чат_несёт_всё_для_шторки() {
        val chat = cases().first { it.getString("kind") == "chat" && it.getString("lang") == "ru" }
        val cover = CoverParser.parse(chat.getJSONObject("cover").toString())!!
        val part = cover.chat!!
        assertEquals("m1", part.messageId)
        assertEquals(1795873555018L, part.ts)
        assertEquals(27.0, part.frameHole, 0.001)
        assertTrue(part.avatar.startsWith("https://togetherly.day/api/files/media/r1/"))
        assertTrue(part.image.contains("thumb=400x400"))
        assertEquals("Вы", part.you)
        assertEquals(3, part.quick.size)
        assertEquals(listOf("reply", "hug", "read"), cover.actions.map { it.id })
        assertTrue(cover.actions.all { it.native })
    }

    @Test
    fun чужие_ссылки_не_проходят() {
        val raw = """{"v":1,"kind":"miss","title":"x","link":"https://evil.example/",
            "art":{"url":"http://plain.example/a.png"},
            "actions":[{"id":"open","label":"О","link":"intent://x"},
                       {"id":"wipe","label":"Стереть"}]}"""
        val cover = CoverParser.parse(raw)!!
        assertEquals("loveapp://open/home", cover.link)
        assertTrue(cover.art.app)          // http — не грузим, ставим иконку
        assertEquals(listOf("open"), cover.actions.map { it.id })  // незнакомое действие выброшено
        assertEquals("loveapp://open/home", cover.actions[0].link)
    }

    @Test
    fun мусор_и_чужая_версия_это_null() {
        assertNull(CoverParser.parse(null))
        assertNull(CoverParser.parse(""))
        assertNull(CoverParser.parse("{не json"))
        assertNull(CoverParser.parse("""{"v":2,"kind":"miss"}"""))
        assertNull(CoverParser.parse("""{"v":1}"""))
    }

    @Test
    fun тоны_и_действия_как_на_сервере() {
        val server = File(root, "pocketbase/hotpath/push_cover.py").readText()
        val tones = Regex("\"tone\": \"([a-z_]+)\"").findAll(server).map { it.groupValues[1] }.toSet()
        assertTrue(tones.size >= 10)
        for (t in tones) assertTrue(t, Tones.known(t))
        val native = Regex("ДЕЙСТВИЯ_ТЕЛЕФОНА = \\(([^)]*)\\)").find(server)!!.groupValues[1]
            .split(",").map { it.trim().trim('"') }.filter { it.isNotEmpty() }.toSet()
        assertEquals(native, CoverParser.NATIVE_ACTIONS)
    }

    @Test
    fun история_без_повторов_и_с_пределом() {
        assertNull(ChatHistory.append(listOf("a", "b"), "b"))
        assertEquals(listOf("a", "b", "c"), ChatHistory.append(listOf("a", "b"), "c"))
        // Свой ответ без номера добавляется всегда.
        assertEquals(listOf("a", ""), ChatHistory.append(listOf("a"), ""))
        val long = (1..ChatHistory.KEEP).map { "m$it" }
        val after = ChatHistory.append(long, "new")!!
        assertEquals(ChatHistory.KEEP, after.size)
        assertEquals("new", after.last())
        assertFalse("m1" in after)
    }

    @Test
    fun номер_как_у_pocketbase() {
        val ids = (1..200).map { PbId.next() }.toSet()
        assertEquals(200, ids.size)
        assertTrue(ids.all { PbId.valid(it) })
        assertFalse(PbId.valid("ABC"))
    }

    @Test
    fun ежедневное_переносится_на_то_же_время() {
        val day = 24 * 3600 * 1000L
        val first = 1_795_000_000_000L
        // Срок прошёл неделю назад — ближайший будущий день, то же время суток.
        val now = first + 7 * day + 1000
        val next = NotifAlarm.nextDay(first, now)
        assertTrue(next > now)
        assertTrue(next - now <= day)
        // Ещё не наступил — не трогаем.
        assertEquals(first + day, NotifAlarm.nextDay(first + day, first))
    }

    @Test
    fun дни_вместе_берут_заголовок_своего_дня() {
        val day = 24 * 3600 * 1000L
        val first = 1_795_000_000_000L
        val e = NotifAlarm.Entry(
            id = 9101, whenMs = first, cover = "{}", title = "10", body = "", tag = "", channel = "c",
            exact = false, daily = true, titles = listOf("10 дней", "11 дней", "12 дней"),
        )
        assertEquals("10 дней", e.titleAt(first))
        assertEquals("12 дней", e.titleAt(first + 2 * day))
        // Список кончился — остаётся последний, до открытия приложения.
        assertEquals("12 дней", e.titleAt(first + 9 * day))
        // Перенос на завтра хранит начало списка.
        val again = NotifAlarm.Entry.of(e.copy(whenMs = first + day).toJson())
        assertEquals("11 дней", again.titleAt(again.whenMs))
    }

    @Test
    fun дни_вместе_в_цветах_темы() {
        val days = cases().first { it.getString("kind") == "days" && it.getString("lang") == "en" }
        val cover = CoverParser.parse(days.getJSONObject("cover").toString())!!
        assertEquals(0xFFFFD9E2.toInt(), cover.colors.tint)
        assertEquals(0xFFBB005B.toInt(), cover.colors.deep)
        assertEquals(0xFFFFB1C8.toInt(), cover.colors.labelNight)
        // Без темы — тон события; неполный набор не годится.
        val plain = cases().first { it.getString("kind") == "days" && it.getString("lang") == "ru" }
        assertEquals(Tones.of("app"), CoverParser.parse(plain.getJSONObject("cover").toString())!!.colors)
        val broken = CoverParser.parse("""{"v":1,"kind":"days","title":"x","accent":{"tint":"#FFFFFF"}}""")!!
        assertNull(broken.accent)
    }

    @Test
    fun ту_скучает_слоями_наряда() {
        val mascot = cases().first { it.getString("kind") == "mascot_miss" && it.getString("lang") == "ru" }
        val big = CoverParser.parse(mascot.getJSONObject("cover").toString())!!.artBig!!
        assertTrue(big.url.endsWith("still_idle_sad.png"))
        assertEquals(1, big.under.size)
        assertEquals(1, big.over.size)
        // Чужие ссылки в слоях не проходят, без картинки слоёв нет.
        val evil = Art.of(JSONObject("""{"url":"https://t/a.png","over":["http://x/b.png","https://t/c.png"]}"""))
        assertEquals(listOf("https://t/c.png"), evil.over)
        assertTrue(Art.of(JSONObject("""{"over":["https://t/c.png"]}""")).over.isEmpty())
    }

    @Test
    fun волна_голосового_и_отмена_смены_пароля() {
        val voice = cases().first { it.getString("kind") == "chat" && it.getString("lang") == "en" }
        val chat = CoverParser.parse(voice.getJSONObject("cover").toString())!!.chat!!
        assertEquals(40, chat.peaks.length)
        assertTrue(chat.peaks.all { it in '0'..'9' })
        val own = cases().first { it.getString("kind") == "pair_reset" && it.getString("lang") == "en" }
        val cover = CoverParser.parse(own.getJSONObject("cover").toString())!!
        assertEquals("pair_reset_own", cover.kind)
        assertEquals(listOf("cancel_reset", "open"), cover.actions.map { it.id })
        assertTrue(cover.actions.first().native)
        assertTrue(cover.done.isNotEmpty())
        // Мусор в волне отбрасывается.
        val dirty = CoverParser.parse("""{"v":1,"kind":"chat","title":"x","chat":{"peaks":"12a3<b>4"}}""")!!
        assertEquals("1234", dirty.chat!!.peaks)
    }

    @Test
    fun список_дней_с_сегодняшнего_дня_и_плашка_после_перезагрузки() {
        val day = 24 * 3600 * 1000L
        // Сегодня 14:00, срабатывание завтра в 00:10, список — с сегодняшнего дня.
        val today = 1_795_000_000_000L
        val tomorrow = today + day
        val e = NotifAlarm.Entry(
            id = 9101, whenMs = tomorrow, cover = "{}", title = "10 дней", body = "", tag = "", channel = "c",
            exact = false, daily = true, ongoing = true, titles = listOf("10 дней", "11 дней", "12 дней"),
            titlesFrom = today,
        )
        // В 00:10 — завтрашнее число, после перезагрузки сегодня — сегодняшнее.
        assertEquals("11 дней", e.titleAt(e.whenMs))
        assertEquals("10 дней", e.titleAt(today + 3600_000L))
        val stored = NotifAlarm.Entry.of(e.toJson())
        assertEquals(today, stored.titlesFrom)
        assertTrue(NotifAlarm.showsAtBoot(stored))
        // Разовое и не постоянное после перезагрузки сразу не показываем.
        assertFalse(NotifAlarm.showsAtBoot(e.copy(ongoing = false)))
        assertFalse(NotifAlarm.showsAtBoot(e.copy(daily = false)))
    }

    @Test
    fun картинка_с_диска_по_адресу_без_пропуска() {
        // Ключ кэша — адрес без пропуска: закрытые фото с пропуском не копятся.
        val a = NotifArt.cacheName("https://togetherly.day/api/files/catalog_items/x/still_a.png")
        val b = NotifArt.cacheName("https://togetherly.day/api/files/catalog_items/x/still_b.png")
        assertNotNull(a)
        assertTrue(a != b)
        assertEquals(a, NotifArt.cacheName("https://togetherly.day/api/files/catalog_items/x/still_a.png"))
        assertNull(NotifArt.cacheName(""))
    }

    @Test
    fun котики_экрана_блокировки_только_свои_и_не_больше_пяти() {
        val lock = cases().first { it.getString("kind") == "mood_lock" }
        val cover = CoverParser.parse(lock.getJSONObject("cover").toString())!!
        assertEquals(listOf("love", "sad"), cover.moods.map { it.id })
        assertTrue(cover.moods.all { it.url.startsWith("https://") })
        // Номер уходит в ссылку настроения: чужие знаки и http не проходят.
        val raw = """{"v":1,"kind":"mood_lock","title":"x","moods":[
            {"id":"love&x=1","label":"a","url":"https://t/a.webp"},
            {"id":"sad","label":"b","url":"http://t/b.webp"},
            {"id":"a","url":"https://t/1"},{"id":"b","url":"https://t/2"},{"id":"c","url":"https://t/3"},
            {"id":"d","url":"https://t/4"},{"id":"e","url":"https://t/5"},{"id":"f","url":"https://t/6"}]}"""
        assertEquals(listOf("a", "b", "c", "d", "e"), CoverParser.parse(raw)!!.moods.map { it.id })
    }

    @Test
    fun буква_без_аватара() {
        assertEquals("А", Tones.monogram(" алина"))
        assertEquals("?", Tones.monogram("  "))
        assertEquals("阿", Tones.monogram("阿琳娜"))
    }
}

"""Обложка уведомления «А» (28.11.2026): python3 test_push_cover.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import push_cover as pc  # noqa: E402

F = "https://togetherly.day/api/files"
КАТАЛОГ = {
    "art_act_miss": (["sm_a.webp", "lg_a.webp", "still_miss.png"], {}),
    "art_act_puzzled": (["still_puzzled.png"], {}),
    "art_act_wake": (["still_wake.png"], {}),
    "art_act_draw": (["still_draw.png"], {}),
    "moti": ([], {"moods": [{"id": "love", "url": f"{F}/catalog_items/moti/love_x.webp"},
                            {"id": "sad", "url": f"{F}/catalog_items/moti/sad_x.webp"}]}),
    "gift_bouquet": (["sm_b.webp", "still_bouquet.png"], {}),
    "frame_hearts": (["still_hearts.png"], {}),
    "art_chest_idle2": (["sm_c.webp", "still_chest.png"], {}),
}


def собрать(kind, lang="ru", **ctx):
    return pc.cover(kind, lang, ctx, КАТАЛОГ.get)


def ids(c):
    return [a["id"] for a in c["actions"]]


class ОтПартнёра(unittest.TestCase):
    def test_скучаю(self):
        c = собрать("miss", from_name="Алина", body="Хочу обнять")
        self.assertEqual(c["v"], 1)
        self.assertEqual(c["kicker"], "Скучаю · Алина")
        self.assertEqual(c["title"], "Скучает по тебе")
        self.assertEqual(c["body"], "Хочу обнять")
        self.assertEqual(c["tone"], "miss")
        self.assertEqual(c["art"], {"url": f"{F}/catalog_items/art_act_miss/still_miss.png"})
        self.assertEqual(ids(c), ["hug", "write"])
        self.assertEqual(c["actions"][0]["label"], "Обнять в ответ")
        # Ссылка `loveapp://miss` у виджета сама шлёт «Скучаю»: нажатие на
        # уведомление обязано только открыть экран.
        self.assertEqual(c["link"], "loveapp://open/miss")

    def test_кнопки_экрана_со_ссылкой_действия_телефона_без(self):
        c = собрать("miss", from_name="Алина", body="Хочу обнять", group_id="g1", event_id="e1")
        self.assertNotIn("link", c["actions"][0])            # обнять — делает телефон
        self.assertEqual(c["actions"][1]["link"], "loveapp://open/chat")  # написать
        self.assertEqual(c["group"], "g1")
        self.assertEqual(c["event_id"], "e1")
        чат = собрать("chat", from_name="Алина", body="Привет", group_id="g1", ts=1700)
        self.assertTrue(all("link" not in a for a in чат["actions"]))
        self.assertEqual(чат["chat"]["ts"], 1700)
        вечер = собрать("evening", title="Как прошёл день?")
        self.assertEqual([a["link"] for a in вечер["actions"]],
                         ["loveapp://open/mood", "loveapp://open/task"])

    def test_у_каждой_обложки_подпись_неудачи(self):
        # «Обнять» и снежок из шторки не повторяются сами: не дошло — человек
        # видит это на своём языке, а не тишину.
        self.assertEqual(собрать("miss", body="x")["failed"], "Не отправилось, открой приложение")
        self.assertEqual(собрать("chest", lang="en", title="t")["failed"],
                         "Didn’t go through, open the app")

    def test_у_каждого_вида_ссылка_на_экран(self):
        for вид in ("miss", "mood", "chat", "memory", "date", "snowball", "gift", "comment",
                    "draw", "plusgift", "pair_reset", "security", "date_remind", "evening", "chest"):
            c = собрать(вид, from_name="Алина", title="Т", body="Б")
            self.assertTrue(c["link"].startswith("loveapp://open/"), вид)
            for a in c["actions"]:
                if a["id"] not in ("reply", "hug", "read", "throw"):
                    self.assertTrue(a["link"].startswith("loveapp://open/"), (вид, a))

    def test_настроение_котиком_моти(self):
        c = собрать("mood", from_name="Алина", mood_id="love", label="Влюблённость")
        self.assertEqual(c["art"], {"url": f"{F}/catalog_items/moti/love_x.webp"})
        self.assertEqual(c["title"], "Влюблённость")
        self.assertEqual(c["kicker"], "Настроение · Алина")
        self.assertEqual(c["tone"], "mood")

    def test_незнакомое_настроение_своя_картинка_нет_значит_иконка(self):
        c = собрать("mood", from_name="Алина", mood_id="custom_123", label="Своё")
        self.assertEqual(c["art"], {"app": True})

    def test_чат_переписка_с_аватаром_в_рамке(self):
        c = собрать("chat", from_name="Алина", body="Ты уже дома?",
                    avatar="pb://media/rec1/profile.jpg", frame="hearts", message_id="m1",
                    group_id="g1", from_uid="u1")
        # Аватар — оригиналом: у `media.file` объявлена одна миниатюра 400x400,
        # и она у аватара тяжелее оригинала (143 КБ против 43 КБ, 28.11.2026).
        self.assertEqual(c["chat"]["avatar"], f"{F}/media/rec1/profile.jpg")
        self.assertEqual(c["chat"]["frame"], f"{F}/catalog_items/frame_hearts/still_hearts.png")
        self.assertEqual(c["chat"]["message_id"], "m1")
        self.assertEqual(len(c["chat"]["quick"]), 3)
        self.assertEqual(ids(c), ["reply", "hug", "read"])
        self.assertEqual(c["title"], "Алина")

    def test_чат_несёт_подписи_для_шторки_и_рамку(self):
        КАТАЛОГ["frame_cloud"] = (["still_cloud.png"], {"hole": 27})
        c = собрать("chat", from_name="Алина", body="Привет", frame="cloud")
        self.assertEqual(c["chat"]["frame_hole"], 27)
        self.assertEqual(собрать("chat", body="x", frame="hearts")["chat"]["frame_hole"], 31)
        self.assertEqual(c["chat"]["you"], "Вы")
        self.assertTrue(c["chat"]["queued"])
        self.assertTrue(c["chat"]["hugged"])

    def test_чат_без_аватара_и_рамки(self):
        c = собрать("chat", from_name="Алина", body="Привет", avatar="", frame="")
        self.assertEqual(c["chat"]["avatar"], "")
        self.assertEqual(c["chat"]["frame"], "")

    def test_воспоминание_с_фото(self):
        c = собрать("memory", from_name="Алина", title="Вечер на крыше",
                    photo="pb://media/rec9/p.webp")
        self.assertEqual(c["art"], {"url": f"{F}/media/rec9/p.webp?thumb=400x400", "auth": True})
        self.assertEqual(c["title"], "Вечер на крыше")

    def test_новая_дата_значком(self):
        c = собрать("date", from_name="Алина", title="Концерт", symbol="theater_comedy")
        self.assertEqual(c["art"], {"symbol": "theater_comedy"})
        self.assertEqual(c["kicker"], "Новая дата · Алина")

    def test_снежок(self):
        c = собрать("snowball", from_name="Алина")
        self.assertEqual(c["art"]["url"], f"{F}/catalog_items/art_act_wake/still_wake.png")
        self.assertEqual(ids(c), ["throw"])


class ИзХуков(unittest.TestCase):
    """Подарок, комментарий, рисование, Плюс, пароль — пушат хуки PocketBase,
    обложку они берут у hotpath (`/internal/push-cover`)."""

    def test_подарок(self):
        c = собрать("gift", from_name="Алина", gift_key="bouquet", title="Букет", body="С запиской")
        self.assertEqual(c["kicker"], "Подарок · Алина")
        self.assertEqual(c["art"], {"url": f"{F}/catalog_items/gift_bouquet/still_bouquet.png"})
        self.assertEqual(c["title"], "Букет")
        self.assertEqual(ids(c), ["open"])

    def test_подарок_рамкой(self):
        c = собрать("gift", from_name="Алина", gift_key="frame_hearts", title="Рамка")
        self.assertEqual(c["art"], {"url": f"{F}/catalog_items/frame_hearts/still_hearts.png"})

    def test_комментарий(self):
        c = собрать("comment", from_name="Алина", body="Хочу туда снова",
                    photo="pb://media/r1/p.webp", title="Вечер на крыше")
        self.assertEqual(c["kicker"], "Комментарий · Алина")
        self.assertEqual(c["art"]["auth"], True)
        self.assertEqual(c["body"], "Хочу туда снова")

    def test_рисование(self):
        c = собрать("draw", from_name="Алина", title="Порисуем?", body="Открой холст")
        self.assertEqual(c["art"]["url"], f"{F}/catalog_items/art_act_draw/still_draw.png")
        self.assertEqual(ids(c), ["open"])

    def test_плюс_знаком_пароль_иконкой(self):
        self.assertEqual(собрать("plusgift", from_name="Алина", title="Плюс")["art"], {"symbol": "add"})
        self.assertEqual(собрать("pair_reset", title="Пароль меняют")["art"], {"app": True})


class ОтПриложения(unittest.TestCase):
    """Обложка — иконка приложения, картинка события — в развёрнутом виде."""

    def test_вечернее(self):
        c = собрать("evening", title="Как прошёл день?", body="Отметь настроение")
        self.assertEqual(c["art"], {"app": True})
        self.assertEqual(c["art_big"], {"url": f"{F}/catalog_items/art_act_puzzled/still_puzzled.png"})
        self.assertEqual(ids(c), ["mood", "task"])
        self.assertEqual(c["kicker"], "Вечернее напоминание")

    def test_напоминание_о_дате(self):
        c = собрать("date_remind", title="Годовщина", body="Завтра", symbol="cake")
        self.assertEqual(c["art"], {"app": True})
        self.assertEqual(c["art_big"], {"symbol": "cake"})

    def test_сундук(self):
        c = собрать("chest", title="Сундук снова полный", body="Загляни")
        self.assertEqual(c["art"], {"app": True})
        self.assertEqual(c["art_big"], {"url": f"{F}/catalog_items/art_chest_idle2/still_chest.png"})
        self.assertEqual(ids(c), ["chest"])


class ЧтоИзЗаписи(unittest.TestCase):
    """Экран блокировки видят и чужие: закрытое уходит без фото и названия."""

    def test_открытое_с_фото_и_названием(self):
        ctx = pc.memory_ctx({"id": "m1", "data": {"title": " Крыша ", "imageUrl": "pb://media/r/p.webp"}}, "Алина")
        self.assertEqual(ctx, {"from_name": "Алина", "title": "Крыша", "photo": "pb://media/r/p.webp",
                               "cover": "", "place": "", "memory_id": "m1"})

    def test_секретное_18_и_капсула_без_фото(self):
        for ключ in ("isSecret", "isAdult", "sealed"):
            данные = {"title": "Тайна", "imageUrl": "pb://media/r/p.webp", "musicCoverUrl": "https://x/a.jpg",
                      "locationName": "Дом", ключ: True}
            # Номер записи остаётся: по нему открывается лента, а не содержимое.
            self.assertEqual(pc.memory_ctx({"id": "m1", "data": данные}, "Алина"),
                             {"from_name": "Алина", "memory_id": "m1"}, ключ)
            c = собрать("memory", **pc.memory_ctx({"id": "m1", "data": данные}, "Алина"))
            self.assertEqual(c["art"], {"app": True}, ключ)
            self.assertNotIn("Тайна", str(c), ключ)

    def test_данные_строкой_как_из_базы(self):
        rec = {"data": '{"isSecret": true, "imageUrl": "pb://media/r/p.webp"}'}
        self.assertEqual(pc.memory_ctx(rec, "Алина"), {"from_name": "Алина", "memory_id": ""})
        self.assertEqual(pc.memory_ctx({"data": "не json"}, "Алина")["photo"], "")

    def test_настроение(self):
        self.assertEqual(pc.mood_ctx({"mood_id": "love", "label": " Влюблённость "}),
                         {"mood_id": "love", "label": "Влюблённость"})


class СвоиПоРасписанию(unittest.TestCase):
    """Уведомления самого приложения по расписанию (капсула, праздник, «Ту
    скучает», приглашение): слева иконка, в развёрнутом картинка события."""

    def test_капсула_значком_письма(self):
        c = собрать("capsule", title="Письмо из прошлого", body="Капсула открылась")
        self.assertEqual(c["kicker"], "Капсула времени")
        self.assertEqual(c["art"], {"app": True})
        self.assertEqual(c["art_big"], {"symbol": "mail"})
        self.assertEqual(c["actions"][0]["link"], "loveapp://open/memories")

    def test_праздник_наградой_или_тортом(self):
        КАТАЛОГ["art_ach_together_365"] = (["still_y.png"], {})
        c = собрать("celebration", title="Год вместе", body="Сегодня", art_id="art_ach_together_365")
        self.assertEqual(c["art_big"]["url"], f"{F}/catalog_items/art_ach_together_365/still_y.png")
        self.assertEqual(собрать("celebration", title="ДР")["art_big"], {"symbol": "cake"})

    def test_настроение_на_экране_блокировки_котики_кнопками(self):
        выбор = [{"id": "love", "label": "Люблю"}, {"id": "sad", "label": "Грущу"},
                 {"id": "pride", "label": "Горжусь"}]
        c = собрать("mood_lock", choices=выбор, group_id="g1", body="Алина: Влюблённость")
        self.assertEqual(c["title"], "Как ты сейчас?")
        self.assertEqual(c["art"], {"app": True})
        self.assertEqual(c["kicker"], "Настроение")
        # Котика нет в наборе (pride) — кнопки нет: розовых рожиц не ставим.
        self.assertEqual([m["id"] for m in c["moods"]], ["love", "sad"])
        self.assertTrue(c["moods"][0]["url"].endswith("/moti/love_x.webp"))
        self.assertEqual(c["group"], "g1")
        отмечено = собрать("mood_lock", choices=выбор, mood_id="love", title="Люблю")
        self.assertEqual(отмечено["art"]["url"], f"{F}/catalog_items/moti/love_x.webp")
        self.assertEqual(отмечено["title"], "Люблю")

    def test_дни_вместе_без_кнопок(self):
        c = собрать("days", title="128 дней вместе", body="И это только начало")
        self.assertEqual(c["kicker"], "Дни вместе")
        self.assertEqual(c["art"], {"app": True})
        self.assertNotIn("art_big", c)
        self.assertEqual(c["actions"], [])
        self.assertEqual(c["link"], "loveapp://open/home")

    def test_ту_скучает_и_приглашение(self):
        КАТАЛОГ["art_act_sad"] = (["still_sad.png"], {})
        КАТАЛОГ["art_guide_wait"] = (["still_wait.png"], {})
        self.assertTrue(собрать("mascot_miss", title="Ту скучает")["art_big"]["url"].endswith("still_sad.png"))
        self.assertTrue(собрать("invite", title="Позови")["art_big"]["url"].endswith("still_wait.png"))
        for вид in ("capsule", "celebration", "mascot_miss", "invite"):
            c = собрать(вид, title="т", from_uid="u1")
            self.assertTrue(c["link"].startswith("loveapp://open/"), вид)
            self.assertNotIn("person", c, вид)


class КакВМакете(unittest.TestCase):
    """Таблица «Все уведомления» макета: волна голосового, обложка трека и
    значок места, фото записи у комментария, «+» у Плюса, «Отменить»."""

    def test_голосовое_волной(self):
        c = собрать("chat", from_name="Алина", body="Голосовое", peaks="0123456789" * 5 + "x")
        self.assertEqual(c["chat"]["peaks"], "0123456789" * 4)
        self.assertEqual(собрать("chat", body="т")["chat"]["peaks"], "")

    def test_воспоминание_обложкой_трека_и_значком_места(self):
        песня = pc.memory_ctx({"id": "m1", "data": {"title": "Наша песня",
                                                   "musicCoverUrl": "https://is1.mzstatic.com/a.jpg"}}, "Алина")
        c = собрать("memory", **песня)
        self.assertEqual(c["art"], {"url": "https://is1.mzstatic.com/a.jpg"})
        self.assertEqual(c["link"], "loveapp://open/memories?memory=m1")
        self.assertEqual([a["id"] for a in c["actions"]], ["open", "comment"])
        self.assertEqual(c["actions"][1]["link"], "loveapp://open/memories?memory=m1&reply=1")
        место = pc.memory_ctx({"id": "m2", "data": {"locationName": "Кафе", "latitude": 47.0}}, "А")
        self.assertEqual(собрать("memory", **место)["art"], {"symbol": "location_on"})
        фото = pc.memory_ctx({"id": "m3", "data": {"imageUrls": ["pb://media/r1/p.webp"],
                                                  "musicCoverUrl": "https://x/a.jpg"}}, "А")
        self.assertEqual(собрать("memory", **фото)["art"]["auth"], True)
        секрет = pc.memory_ctx({"id": "m4", "data": {"isSecret": True, "musicCoverUrl": "https://x/a.jpg"}}, "А")
        self.assertEqual(собрать("memory", **секрет)["art"], {"app": True})

    def test_комментарий_с_фото_записи_и_ответом(self):
        c = собрать("comment", from_name="Алина", body="Хочу туда", memory_id="m1",
                    photo="pb://media/r1/p.webp")
        self.assertEqual(c["art"]["auth"], True)
        self.assertEqual(c["actions"][0], {"id": "comment", "label": "Ответить",
                                           "link": "loveapp://open/memories?memory=m1&reply=1"})

    def test_плюс_знаком_и_что_открылось(self):
        c = собрать("plusgift", from_name="Алина", title="Togetherly+")
        self.assertEqual(c["art"], {"symbol": "add"})
        self.assertEqual(c["actions"][0]["label"], "Что открылось")

    def test_отмена_смены_пароля_только_хозяину(self):
        свой = собрать("pair_reset", title="Ваш пароль меняют", role="own")
        # Свой вид — своя категория кнопок на iPhone.
        self.assertEqual(свой["kind"], "pair_reset_own")
        self.assertEqual([a["id"] for a in свой["actions"]], ["cancel_reset", "open"])
        self.assertNotIn("link", свой["actions"][0])
        self.assertEqual(свой["done"], "Смена пароля отменена")
        партнёру = собрать("pair_reset", title="Код для Алины")
        self.assertEqual([a["id"] for a in партнёру["actions"]], ["open"])
        self.assertNotIn("done", партнёру)

    def test_поблагодарить_за_подарок(self):
        c = собрать("gift", from_name="Алина", gift_key="bouquet", title="Букет", gift_id="g9")
        self.assertEqual([a["id"] for a in c["actions"]], ["open", "thank"])
        self.assertNotIn("link", c["actions"][1])
        self.assertEqual(c["event_id"], "g9")
        self.assertEqual(c["done"], "Спасибо отправлено")
        # Звезде нужно желание, рамку не принимают, без номера отвечать некуда.
        for ctx in ({"gift_key": "star", "gift_id": "g1"}, {"gift_key": "frame_hearts", "gift_id": "g1"},
                    {"gift_key": "bouquet"}):
            c = собрать("gift", title="т", **ctx)
            self.assertEqual([a["id"] for a in c["actions"]], ["open"], ctx)
            self.assertNotIn("done", c)

    def test_ту_скучает_в_своём_наряде(self):
        # Записи сцены и вещи — только на этот тест: без сцены другие тесты
        # ждут прежнего грустного Ту.
        КАТАЛОГ["art_cloud_idle_sad"] = (["still_idle_sad.png"], {})
        КАТАЛОГ["art_tuw_acorn_idle_sad_f"] = (["still_acorn.png"], {})
        try:
            c = собрать("mascot_miss", title="Ту скучает", wear_over=["art_tuw_acorn_idle_sad_f", "art_tuw_x"])
            self.assertTrue(c["art_big"]["url"].endswith("/art_cloud_idle_sad/still_idle_sad.png"))
            # Вещи без записи пропускаются, а не ломают картинку.
            self.assertEqual(len(c["art_big"]["over"]), 1)
            self.assertNotIn("under", c["art_big"])
            # Без наряда — та же сцена без слоёв.
            self.assertEqual(set(собрать("mascot_miss", title="т")["art_big"]), {"url"})
        finally:
            КАТАЛОГ.pop("art_cloud_idle_sad", None)
            КАТАЛОГ.pop("art_tuw_acorn_idle_sad_f", None)
        # Сцены нет — прежний грустный Ту, и слои не прикладываются.
        КАТАЛОГ["art_act_sad"] = (["still_sad.png"], {})
        прежний = собрать("mascot_miss", title="т", wear_over=["art_tuw_acorn_idle_sad_f"])["art_big"]
        self.assertTrue(прежний["url"].endswith("still_sad.png"))
        self.assertNotIn("over", прежний)

    def test_дни_вместе_в_цветах_темы(self):
        тема = {"tint": "#ffd9e2", "label": "#8d4a5d", "deep": "#bb005b", "label_night": "#ffb1c8"}
        c = собрать("days", title="128 дней вместе", accent=тема)
        self.assertEqual(c["accent"], {k: v.upper() for k, v in тема.items()})
        # Кривой цвет или неполный набор — нейтральный тон, а не мусор в шторке.
        for плохо in ({**тема, "deep": "red"}, {"tint": "#FFFFFF"}, "#FFFFFF"):
            self.assertNotIn("accent", собрать("days", title="т", accent=плохо))

    def test_раскраска_своей_картинкой(self):
        c = собрать("draw", from_name="Алина", title="Порисуем?", coloring="snowman")
        self.assertEqual(c["art"], {"url": "https://togetherly.day/coloring/snowman_thumb.jpg"})
        # Чужое имя или своя раскраска (картинки на сайте нет) — Ту с карандашом.
        for чужое in ("../etc", "my_own_42", ""):
            self.assertTrue(собрать("draw", title="т", coloring=чужое)["art"]["url"].endswith("still_draw.png"))
        for имя in pc.РАСКРАСКИ:
            путь = os.path.join(os.path.dirname(__file__), "..", "pb_public", "coloring", f"{имя}_thumb.jpg")
            self.assertTrue(os.path.exists(путь), имя)

    def test_сезонный_сундук(self):
        КАТАЛОГ["chest_winter"] = (["idle.webp", "still_w.png"], {})
        c = собрать("chest", title="т", art_id="chest_winter")
        self.assertTrue(c["art_big"]["url"].endswith("/chest_winter/still_w.png"))
        self.assertTrue(собрать("chest", title="т")["art_big"]["url"].endswith("still_chest.png"))
        # Записи нет — обычный, а не иконка.
        self.assertTrue(собрать("chest", title="т", art_id="chest_x")["art_big"]["url"].endswith("still_chest.png"))


class ЗовВЛентуИЗначок(unittest.TestCase):
    """Зов в совместную ленту — событие партнёра (Ту с телефоном, вход в
    ту же ленту одним нажатием); значок в подарок — от приложения."""

    def test_зов_в_ленту_ведёт_в_ту_же_ленту(self):
        КАТАЛОГ["art_act_phone"] = (["still_phone.png"], {})
        c = собрать("reels", from_name="Алина", title="Алина зовёт смотреть TikTok", body="Заходи",
                    feed="tiktok", group_id="g1", from_uid="u1")
        self.assertEqual(c["kicker"], "Ленты вдвоём · Алина")
        self.assertEqual(c["title"], "Алина зовёт смотреть TikTok")
        self.assertTrue(c["art"]["url"].endswith("/art_act_phone/still_phone.png"))
        self.assertEqual(c["link"], "loveapp://open/reels?feed=tiktok&group=g1")
        self.assertEqual(c["actions"], [{"id": "join", "label": "Смотреть вместе",
                                         "link": "loveapp://open/reels?feed=tiktok&group=g1"}])
        self.assertEqual(c["person"]["uid"], "u1")

    def test_зов_без_ленты_открывает_ленты(self):
        c = собрать("reels", title="т")
        self.assertEqual(c["link"], "loveapp://open/reels")

    def test_значок_от_приложения(self):
        c = собрать("badge", title="Вам вручён значок", body="Спасибо", from_uid="u1")
        self.assertEqual(c["kicker"], "Новый значок")
        self.assertEqual(c["art"], {"app": True})
        self.assertEqual(c["art_big"], {"symbol": "workspace_premium"})
        self.assertEqual(c["link"], "loveapp://open/profile")
        self.assertNotIn("person", c)


class Отправитель(unittest.TestCase):
    """iPhone ставит слева аватар партнёра в рамке (уведомление о сообщении):
    у событий партнёра в обложке есть `person`, у уведомлений приложения — нет."""

    def test_у_событий_партнёра_аватар_и_рамка(self):
        КАТАЛОГ["frame_cloud"] = (["still_cloud.png"], {"hole": 27})
        for вид in ("miss", "mood", "chat", "memory", "gift", "draw", "snowball", "date", "comment"):
            c = собрать(вид, from_name="Алина", from_uid="u1", avatar="pb://media/r1/a.jpg", frame="cloud")
            self.assertEqual(c["person"], {
                "uid": "u1", "name": "Алина", "avatar": f"{F}/media/r1/a.jpg",
                "frame": f"{F}/catalog_items/frame_cloud/still_cloud.png", "frame_hole": 27,
            }, вид)

    def test_у_уведомлений_приложения_отправителя_нет(self):
        for вид in ("evening", "chest", "date_remind", "pair_reset", "security", "plusgift"):
            c = собрать(вид, from_name="Алина", from_uid="u1", avatar="pb://media/r1/a.jpg", title="т")
            self.assertNotIn("person", c, вид)

    def test_без_номера_отправителя_нет(self):
        self.assertNotIn("person", собрать("miss", from_name="Алина", body="x"))


class КомуДанными(unittest.TestCase):
    """Пуш только данными — лишь токену, за который ручается сборка с
    отрисовкой: старая сборка на втором телефоне того же человека
    переписывает `fcm_token`, а метка остаётся."""

    def test_метка_и_свой_токен(self):
        self.assertTrue(pc.android_draws_itself(1, "tokA", "tokA"))

    def test_токен_переписала_старая_сборка(self):
        self.assertFalse(pc.android_draws_itself(1, "tokA", "tokB"))

    def test_без_метки_и_без_токена(self):
        self.assertFalse(pc.android_draws_itself(0, "tokA", "tokA"))
        self.assertFalse(pc.android_draws_itself(1, "", ""))
        self.assertFalse(pc.android_draws_itself(None, None, "tokA"))


class Прочее(unittest.TestCase):
    def test_язык_получателя(self):
        c = собрать("miss", lang="en", from_name="Alina", body="I miss you")
        self.assertEqual(c["kicker"], "Missing you · Alina")
        self.assertEqual(c["actions"][0]["label"], "Hug back")

    def test_все_подписи_на_девяти_языках(self):
        import push_texts as pt
        for ключ in pc.КЛЮЧИ_ТЕКСТОВ:
            for язык in pt.ЯЗЫКИ:
                self.assertTrue(pt.ТЕКСТЫ[ключ].get(язык), f"{ключ}:{язык}")

    def test_подписи_для_dart_и_примеры_свежие(self):
        # Dart и Kotlin сверяются с этими файлами: правишь тексты или обложку —
        # перезапусти make_push_cover_fixtures.py.
        import make_push_cover_fixtures as mk
        root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
        with open(os.path.join(root, "lib", "l10n", "push_cover_texts.dart"), encoding="utf-8") as f:
            self.assertEqual(f.read(), mk.dart_texts())
        import json
        with open(os.path.join(root, "test", "fixtures", "push_cover_cases.json"), encoding="utf-8") as f:
            saved = json.load(f)
        for case in saved["cases"]:
            self.assertEqual(case["cover"], pc.cover(case["kind"], case["lang"], case["ctx"], mk.look),
                             case["kind"])

    def test_незнакомый_вид_без_обложки(self):
        self.assertIsNone(собрать("wallet"))

    def test_без_имени_партнёр(self):
        c = собрать("miss", body="Хочу обнять")
        self.assertEqual(c["kicker"], "Скучаю · Партнёр")


class Совместимость(unittest.TestCase):
    def test_ждут_ответов_а_не_карту(self):
        c, карта = собрать("fortune", from_name="Катя", duo=1), собрать("fortune", from_name="Катя")
        self.assertEqual(c["kicker"], "Совместимость · Катя")
        self.assertEqual(c["title"], "Катя ждёт твоих ответов")
        self.assertEqual(c["actions"][0]["label"], "Ответить")
        self.assertEqual(карта["actions"][0]["label"], "Вытянуть карту")


if __name__ == "__main__":
    unittest.main(verbosity=1)

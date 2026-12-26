# -*- coding: utf-8 -*-
"""Обложка уведомления «А» (макет принят 28.11.2026, план
`docs/superpowers/plans/2026-11-28-notifications-cover.md`).

Сервер собирает для пуша поле `cover`: подпись «что и от кого», заголовок,
строку текста, тон (цвет плашки рисует приложение), картинку и кнопки на
языке получателя. Android новой сборки рисует уведомление сам по этому полю,
iPhone берёт картинку миниатюрой и аватар партнёра.

Правила владельца:
  * у событий партнёра обложка — его событие: Ту в позе, котик «Моти»,
    подарок, фото, аватар в рамке;
  * у уведомлений самого приложения обложка — его иконка (`{"app": true}`),
    картинка события — в развёрнутом виде (`art_big`);
  * настроение — котики «Моти», не розовые рожицы.

Картинки каталога — `still_*` записи (`catalog_items`), «Моти» — ссылки из
записи набора. Фото и аватары — из `media`: аватары открыты всем, фото
закрыты, телефон берёт к ним пропуск своим входом (`auth: true`).
"""

import json
from urllib.parse import quote

from push_texts import пуш

ФАЙЛЫ = "https://togetherly.day/api/files"


def memory_ctx(rec: dict, имя: str) -> dict:
    """Что показать в обложке нового воспоминания. Секретное, «18+» и
    запечатанная капсула (`data.isSecret`, `isAdult`, `sealed` — булевы, как
    пишет `Memory.toJson`) уходят без фото и названия: экран блокировки видят
    и чужие."""
    данные = rec.get("data")
    if isinstance(данные, str):
        try:
            данные = json.loads(данные)
        except ValueError:
            данные = {}
    if not isinstance(данные, dict):
        данные = {}
    номер = str(rec.get("id") or "")
    if данные.get("isSecret") or данные.get("isAdult") or данные.get("sealed"):
        return {"from_name": имя, "memory_id": номер}
    фото = данные.get("imageUrl") or next(iter(данные.get("imageUrls") or []), "")
    # Без фото — обложка трека, книги или постер фильма; у места — значок.
    обложка = данные.get("musicCoverUrl") or данные.get("bookCoverUrl") or данные.get("moviePosterUrl") or ""
    место = данные.get("latitude") is not None or bool(str(данные.get("locationName") or "").strip())
    return {"from_name": имя, "title": str(данные.get("title") or "").strip(),
            "photo": str(фото or ""), "cover": str(обложка), "place": "1" if место else "",
            "memory_id": номер}


def mood_ctx(rec: dict) -> dict:
    return {"mood_id": rec.get("mood_id") or "", "label": str(rec.get("label") or "").strip()}

# Все ключи подписей обложки: тест проверяет, что у каждого девять языков.
КЛЮЧИ_ТЕКСТОВ = (
    "c_miss", "c_mood", "c_mood_today", "c_memory", "c_memory_new", "c_date_new", "c_date",
    "c_snow", "c_evening", "c_chest", "c_gift", "c_comment", "c_draw", "c_security",
    "a_hug_back", "a_hug", "a_write", "a_reply", "a_read", "a_open", "a_watch", "a_throw",
    "a_mood", "a_task", "a_chest", "a_mood_back", "a_open_gift", "a_canvas",
    "q_hug", "q_miss", "q_love", "c_you", "c_queued", "c_hugged", "c_failed",
    "c_capsule", "c_celebration", "c_mascot", "c_invite", "a_open_letter", "c_days", "c_how_now",
    "c_reels", "a_join", "c_badge", "a_plus_see", "a_cancel_reset", "c_reset_cancelled", "c_plus",
    "a_thank", "c_thanked",
    "c_map", "a_show_place", "c_fortune", "a_draw_card", "c_duo", "a_duo", "c_watch",
)


def _каталог(look, item_id):
    """Ссылка на неподвижную картинку записи каталога или None."""
    found = look(item_id) if look else None
    if not found:
        return None
    files, _data = found
    for name in files or []:
        if str(name).startswith("still_"):
            return f"{ФАЙЛЫ}/catalog_items/{item_id}/{name}"
    return None


def _моти(look, mood_id):
    found = look("moti") if look else None
    if not found or not mood_id:
        return None
    _files, data = found
    for mood in (data or {}).get("moods") or []:
        if mood.get("id") == mood_id and mood.get("url"):
            return mood["url"]
    return None


def _дырка_рамки(look, ключ):
    """`data.hole` рамки (18..31), как `AvatarFrame.fromCatalog`; нет — 31."""
    found = look("frame_" + ключ) if (look and ключ) else None
    hole = (found[1] or {}).get("hole") if found else None
    if isinstance(hole, (int, float)) and not isinstance(hole, bool):
        return max(18, min(31, hole))
    return 31


def android_draws_itself(notif_v, notif_v_token, fcm_token) -> bool:
    """Слать ли Android пуш только данными (рисует сборка, `notif/NotifCover.kt`).

    Метка стоит на человеке, а токен FCM у него один: старая сборка на втором
    телефоне (или после отката) переписывает `fcm_token`, а `notif_v`
    остаётся, и пуш данными ушёл бы в тишину. Поэтому сборка с отрисовкой
    пишет рядом токен, за который ручается (`notif_v_token`), и данными шлём
    только ему."""
    try:
        v = int(notif_v or 0)
    except (TypeError, ValueError):
        v = 0
    token = (fcm_token or "").strip()
    return v >= 1 and bool(token) and (notif_v_token or "").strip() == token


def _из_медиа(pb, size=None):
    """`pb://media/<запись>/<файл>` → ссылка PocketBase; [size] — миниатюра.

    У `media.file` объявлена одна миниатюра — 400x400; другой размер
    PocketBase отдаёт оригиналом."""
    pb = (pb or "").strip()
    if not pb.startswith("pb://"):
        return pb if pb.startswith("https://") else ""
    path = pb[len("pb://"):]
    return f"{ФАЙЛЫ}/{path}" + (f"?thumb={size}" if size else "")


# Хрустальный шар с экрана гадания, лежит рядом со страницей.
ШАР_ГАДАНИЯ = "https://togetherly.day/fortune/push.png"


def _картинка(url, **extra):
    return {"url": url, **extra} if url else {"app": True}


def _обложка_записи(ctx):
    """Картинка воспоминания: фото (закрытое, с пропуском), без него —
    обложка трека, книги или постер фильма, без неё — значок места, иначе
    иконка приложения (макет «Все уведомления»)."""
    фото = _из_медиа(ctx.get("photo"), "400x400")
    if фото:
        return {"url": фото, "auth": True}
    обложка = str(ctx.get("cover") or "").strip()
    if обложка.startswith("pb://"):
        return {"url": _из_медиа(обложка, "400x400"), "auth": True}
    if обложка.startswith("https://"):
        return {"url": обложка}
    if ctx.get("place"):
        return {"symbol": "location_on"}
    return {"app": True}


def _тон_темы(raw):
    """Цвета темы человека (макет: у «Дней вместе» — «цвет темы человека»):
    четыре цвета `#RRGGBB` с теми же ролями, что у тона. Иначе None."""
    if not isinstance(raw, dict):
        return None
    out = {}
    for ключ in ("tint", "label", "deep", "label_night"):
        цвет = str(raw.get(ключ) or "")
        if len(цвет) != 7 or not цвет.startswith("#") or any(с not in "0123456789abcdefABCDEF" for с in цвет[1:]):
            return None
        out[ключ] = цвет.upper()
    return out


def _экран_записи(ctx, ответ=False):
    """Лента на этом воспоминании; [ответ] — сразу с полем комментария."""
    номер = str(ctx.get("memory_id") or "").strip()
    if not номер:
        return "memories"
    return f"memories?memory={номер}" + ("&reply=1" if ответ else "")


def _экран_комнаты(ctx, экран):
    """Комната просмотра пары. Ролик едет в ссылке на случай, если позвавший
    успел выйти и передать его в комнате уже некому. Набор знаков как у
    `Uri.encodeComponent` в Dart: ссылки сверяются примерами.

    [экран] — что откроют сборки, которые метки `watch=1` не знают: `reels` у
    них ведёт на вкладку «Смотрим», `dates` — в «Наши даты»."""
    части = [ключ + "=" + quote(знач, safe="!*'()")
             for ключ, знач in (("group", str(ctx.get("group_id") or "").strip()),
                                ("src", str(ctx.get("src") or "").strip())) if знач]
    return экран + "?" + "&".join(["watch=1"] + части)


# Куда ведёт нажатие: своё пространство ссылок уведомлений. Ссылки виджетов
# сами делают дело (`loveapp://miss` шлёт «Скучаю»), а уведомление только
# открывает экран.
ОТКРЫТЬ = "loveapp://open/"

# Кнопки, которые телефон выполняет сам, не открывая приложение: ответ
# текстом, «обнять», «прочитано», снежок в ответ. У остальных — ссылка.
ДЕЙСТВИЯ_ТЕЛЕФОНА = ("reply", "hug", "read", "throw", "cancel_reset", "thank")

# Встроенные раскраски (`ColoringPicture.all` приложения): их превью лежат на
# сайте, `pb_public/coloring/<id>_thumb.jpg`. Сверяет push_cover_test.dart.
РАСКРАСКИ = ("cafe", "castle", "rain", "ferris", "metro", "camping", "festival", "baking", "beach",
             "gaming", "snowman", "gingerbread", "xmas_cookies")

# Подарки, которые принимают ответом текстом (`Gift.wantsReply` приложения):
# «Поблагодарить» без текста им не годится. Сверяет push_cover_test.dart.
ПОДАРКИ_С_ОТВЕТОМ = ("star",)


def _кнопки(lang, *items):
    """(id, ключ подписи) — действие телефона; (id, ключ, экран) — открыть экран."""
    out = []
    for item in items:
        кнопка = {"id": item[0], "label": пуш(item[1], lang)}
        if len(item) > 2:
            кнопка["link"] = ОТКРЫТЬ + item[2]
        out.append(кнопка)
    return out


# События партнёра: у них в обложке отправитель (`person`) — iPhone ставит
# его аватар в рамке слева, как у сообщения в мессенджере. У уведомлений
# самого приложения и служебных (Плюс, пароль) слева иконка приложения.
ОТ_ПАРТНЁРА = ("miss", "mood", "chat", "memory", "date", "snowball", "gift", "comment", "draw", "reels",
               "live_ask", "place_arrive", "fortune", "watch")


def cover(kind, lang, ctx, look):
    """Поле `cover` пуша вида [kind] на языке [lang] или None, если вид
    обложки не знает (пуш уходит по-старому). Подробности — `_cover`."""
    out = _cover(kind, lang, ctx, look)
    uid = str(ctx.get("from_uid") or "")
    if out is not None and kind in ОТ_ПАРТНЁРА and uid:
        frame = (ctx.get("frame") or "").strip()
        out["person"] = {
            "uid": uid,
            "name": (ctx.get("from_name") or "").strip() or пуш("partner", lang),
            # Аватар оригиналом: он маленький, а миниатюра 400x400 тяжелее.
            "avatar": _из_медиа(ctx.get("avatar")),
            "frame": (_каталог(look, "frame_" + frame) or "") if frame else "",
            "frame_hole": _дырка_рамки(look, frame),
        }
    return out


def _cover(kind, lang, ctx, look):
    """Поле `cover` пуша вида [kind] на языке [lang] или None, если вид
    обложки не знает (пуш уходит по-старому).

    [ctx] — что известно о событии: `from_name`, `body`, `title`, `label`,
    `mood_id`, `photo`, `avatar`, `frame`, `message_id`, `group_id`,
    `from_uid`, `symbol`. [look] — запись каталога по id: `(files, data)`.
    """
    имя = (ctx.get("from_name") or "").strip() or пуш("partner", lang)
    body = (ctx.get("body") or "").strip()
    title = (ctx.get("title") or "").strip()
    # `failed` — подпись, если действие из шторки не дошло: «обнять» и
    # снежок сами не повторяются.
    base = {"v": 1, "kind": kind, "failed": пуш("c_failed", lang)}
    # Пара события: «обнять» и снежок телефон шлёт в неё сам.
    if ctx.get("group_id"):
        base["group"] = str(ctx["group_id"])

    if kind == "miss":
        return base | {
            "kicker": f"{пуш('c_miss', lang)} · {имя}",
            "title": title or пуш("miss_title", lang),
            "body": body,
            "tone": "miss",
            "art": _картинка(_каталог(look, "art_act_miss")),
            "actions": _кнопки(lang, ("hug", "a_hug_back"), ("write", "a_write", "chat")),
            "link": ОТКРЫТЬ + "miss",
            # Импульс, на который «обнять в ответ» отвечает (`replyTo`).
            "event_id": str(ctx.get("event_id") or ""),
        }

    if kind == "mood":
        return base | {
            "kicker": f"{пуш('c_mood', lang)} · {имя}",
            "title": (ctx.get("label") or "").strip() or пуш("mood_title", lang),
            "body": body or пуш("c_mood_today", lang),
            "tone": "mood",
            "art": _картинка(_моти(look, ctx.get("mood_id"))),
            "actions": _кнопки(lang, ("mood_back", "a_mood_back", "mood")),
            "link": ОТКРЫТЬ + "mood",
        }

    if kind == "chat":
        return base | {
            "kicker": пуш("message", lang),
            "title": имя,
            "body": body,
            "tone": "chat",
            # Аватар оригиналом: он маленький, а миниатюра 400x400 тяжелее.
            "art": _картинка(_из_медиа(ctx.get("avatar"))),
            "actions": _кнопки(lang, ("reply", "a_reply"), ("hug", "a_hug"), ("read", "a_read")),
            "link": ОТКРЫТЬ + "chat",
            "chat": {
                "from_uid": ctx.get("from_uid") or "",
                "from_name": имя,
                "group_id": ctx.get("group_id") or "",
                "message_id": ctx.get("message_id") or "",
                # Время сообщения: «прочитано» отмечает до него, а не до «сейчас».
                "ts": int(ctx.get("ts") or 0),
                "avatar": _из_медиа(ctx.get("avatar")),
                "frame": (_каталог(look, "frame_" + ctx["frame"]) or "") if ctx.get("frame") else "",
                # Радиус фото под рамкой в единицах 0..100 (`AvatarFrame.hole`):
                # фото ужимается, чтобы рамка не закрывала его край.
                "frame_hole": _дырка_рамки(look, ctx.get("frame")),
                # Подписи для шторки без сети: свои ответы, ответ в очереди,
                # отправленное объятие.
                "you": пуш("c_you", lang),
                "queued": пуш("c_queued", lang),
                "hugged": пуш("c_hugged", lang),
                "image": _из_медиа(ctx.get("photo"), "400x400"),
                # Голосовое — волна из 40 цифр (`VoicePeaks`), телефон рисует её
                # картинкой в переписке, как пузырь в чате.
                "peaks": "".join(ч for ч in str(ctx.get("peaks") or "") if ч.isdigit())[:40],
                "quick": [пуш("q_hug", lang), пуш("q_miss", lang), пуш("q_love", lang)],
            },
        }

    if kind == "memory":
        return base | {
            "kicker": f"{пуш('c_memory', lang)} · {имя}",
            "title": title or пуш("c_memory_new", lang),
            "body": body,
            "tone": "memory",
            "art": _обложка_записи(ctx),
            "actions": _кнопки(lang, ("open", "a_watch", _экран_записи(ctx)),
                               ("comment", "a_reply", _экран_записи(ctx, ответ=True))),
            "link": ОТКРЫТЬ + _экран_записи(ctx),
        }

    if kind == "date":
        символ = (ctx.get("symbol") or "").strip()
        return base | {
            "kicker": f"{пуш('c_date_new', lang)} · {имя}",
            "title": title or пуш("date_untitled", lang),
            "body": body,
            "tone": "date",
            "art": {"symbol": символ} if символ else {"app": True},
            "actions": _кнопки(lang, ("open", "a_open", "dates")),
            "link": ОТКРЫТЬ + "dates",
        }

    if kind == "snowball":
        return base | {
            "kicker": f"{пуш('c_snow', lang)} · {имя}",
            "title": title or пуш("snow_title", lang),
            "body": body or пуш("snow_body", lang),
            "tone": "snow",
            "art": _картинка(_каталог(look, "art_act_wake")),
            "actions": _кнопки(lang, ("throw", "a_throw")),
            "link": ОТКРЫТЬ + "home",
        }

    # Совместная карта (12.12.2026): «Попросить», когда партнёр не делится
    # местом. Нажатие и кнопка открывают карту, включить показ — там.
    if kind == "live_ask":
        return base | {
            "kicker": f"{пуш('c_map', lang)} · {имя}",
            "title": title or пуш("live_ask_title", lang),
            "body": body or пуш("live_ask_body", lang),
            "tone": "date",
            "art": {"symbol": "near_me"},
            "actions": _кнопки(lang, ("open", "a_show_place", "map")),
            "link": ОТКРЫТЬ + "map",
        }

    # Гадание (24.12.2026): партнёр спросил и вытянул карту, ждёт вторую.
    # `duo` — совместимость (27.12.2026): ждут не карту, а ответы.
    if kind == "fortune":
        duo = bool(ctx.get("duo"))
        return base | {
            "kicker": f"{пуш('c_duo' if duo else 'c_fortune', lang)} · {имя}",
            "title": title or пуш("duo_title" if duo else "fortune_title", lang).format(name=имя),
            "body": body or пуш("duo_body" if duo else "fortune_body", lang),
            "tone": "date",
            "art": {"url": ШАР_ГАДАНИЯ},
            "actions": _кнопки(lang, ("open", "a_duo" if duo else "a_draw_card", "fortune")),
            "link": ОТКРЫТЬ + "fortune",
        }

    # Наши точки (TOG-7): «Аня пришла: Дом». Картинка — значок точки.
    if kind == "place_arrive":
        значок = (ctx.get("symbol") or "").strip() or "location_on"
        return base | {
            "kicker": f"{пуш('c_map', lang)} · {имя}",
            "title": title or имя,
            "body": body or пуш("point_body", lang),
            "tone": "date",
            "art": {"symbol": значок},
            "actions": _кнопки(lang, ("open", "a_open", "map")),
            "link": ОТКРЫТЬ + "map",
        }

    # ── Из хуков PocketBase (`/internal/push-cover`) ──

    if kind == "gift":
        ключ = (ctx.get("gift_key") or "").strip()
        # Подарком бывает и рамка (`frame_<ключ>` — своя запись каталога).
        запись = ключ if ключ.startswith("frame_") else ("gift_" + ключ if ключ else "")
        подарок = str(ctx.get("gift_id") or "").strip()
        # «Поблагодарить» прямо из шторки — тот же отклик, что принятие в
        # приложении. Звезде нужно желание текстом, рамку не принимают.
        спасибо = bool(подарок) and bool(ключ) and not ключ.startswith("frame_") \
            and ключ not in ПОДАРКИ_С_ОТВЕТОМ
        кнопки = (("open", "a_open_gift", "gifts"),) + ((("thank", "a_thank"),) if спасибо else ())
        return base | {
            "kicker": f"{пуш('c_gift', lang)} · {имя}",
            "title": title or пуш("c_gift", lang),
            "body": body,
            "tone": "gift",
            "art": _картинка(_каталог(look, запись) if запись else None),
            "actions": _кнопки(lang, *кнопки),
            "link": ОТКРЫТЬ + "gifts",
            **({"event_id": подарок, "done": пуш("c_thanked", lang)} if спасибо else {}),
        }

    if kind == "comment":
        # Фото записи, к которой комментарий (`/internal/push-cover` берёт
        # её по `memory_id`): «Ответить» открывает запись с полем комментария.
        return base | {
            "kicker": f"{пуш('c_comment', lang)} · {имя}",
            "title": title or пуш("c_memory", lang),
            "body": body,
            "tone": "memory",
            "art": _обложка_записи(ctx),
            "actions": _кнопки(lang, ("comment", "a_reply", _экран_записи(ctx, ответ=True)),
                               ("open", "a_open", _экран_записи(ctx))),
            "link": ОТКРЫТЬ + _экран_записи(ctx),
        }

    if kind == "draw":
        # Зовёт раскрашивать — картинка этой раскраски (превью лежат в
        # `pb_public/coloring/`), иначе Ту с карандашом.
        раскраска = str(ctx.get("coloring") or "").strip()
        картинка = f"https://togetherly.day/coloring/{раскраска}_thumb.jpg" if раскраска in РАСКРАСКИ \
            else _каталог(look, "art_act_draw")
        return base | {
            "kicker": f"{пуш('c_draw', lang)} · {имя}",
            "title": title,
            "body": body,
            "tone": "draw",
            "art": _картинка(картинка),
            "actions": _кнопки(lang, ("open", "a_canvas", "draw")),
            "link": ОТКРЫТЬ + "draw",
        }

    if kind == "reels":
        # Партнёр зовёт в совместную ленту: Ту с телефоном, нажатие сразу
        # входит в ту же ленту (`_openFromNotification`, `TogetherLauncher`).
        лента = str(ctx.get("feed") or "").strip()
        пара = str(ctx.get("group_id") or "").strip()
        экран = "reels" + (f"?feed={лента}&group={пара}" if лента and пара else "")
        return base | {
            "kicker": f"{пуш('c_reels', lang)} · {имя}",
            "title": title,
            "body": body,
            "tone": "draw",
            "art": _картинка(_каталог(look, "art_act_phone")),
            "actions": _кнопки(lang, ("join", "a_join", экран)),
            "link": ОТКРЫТЬ + экран,
        }

    if kind == "watch":
        # Партнёр зовёт в комнату совместного просмотра (TOG-123): нажатие
        # входит в комнату.
        экран = _экран_комнаты(ctx, "reels")
        return base | {
            "kicker": f"{пуш('c_watch', lang)} · {имя}",
            "title": title,
            "body": body,
            "tone": "draw",
            "art": _картинка(_каталог(look, "art_act_phone")),
            "actions": _кнопки(lang, ("join", "a_join", экран)),
            "link": ОТКРЫТЬ + экран,
        }

    if kind == "plusgift":
        # Знак Плюса на тёплой плашке (макет): подарок партнёра, а не реклама.
        return base | {
            "kicker": f"{пуш('c_gift', lang)} · {имя}",
            "title": title,
            "body": body,
            "tone": "plus",
            "art": {"symbol": "add"},
            "actions": _кнопки(lang, ("open", "a_plus_see", "plus")),
            "link": ОТКРЫТЬ + "plus",
        }

    if kind == "plus":
        # Плюс оплачен на сайте — от приложения: иконка, без картинок события.
        return base | {
            "kicker": пуш("c_plus", lang),
            "title": title,
            "body": body,
            "tone": "plus",
            "art": {"app": True},
            "actions": _кнопки(lang, ("open", "a_plus_see", "plus")),
            "link": ОТКРЫТЬ + "plus",
        }

    if kind in ("pair_reset", "pair_reset_own", "security"):
        # Хозяину аккаунта, чей пароль меняют через партнёра, — «Отменить»
        # прямо из шторки (`/api/auth/partner-reset/cancel`). Вид свой
        # (`pair_reset_own`): на iPhone кнопки задаёт категория `tg_<вид>`,
        # и партнёру с кодом «Отменить» не нужна.
        свой = kind == "pair_reset_own" or (kind == "pair_reset" and ctx.get("role") == "own")
        кнопки = (("cancel_reset", "a_cancel_reset"), ("open", "a_open", "home")) if свой \
            else (("open", "a_open", "home"),)
        if свой:
            base["kind"] = "pair_reset_own"
        return base | {
            "kicker": пуш("c_security", lang),
            "title": title,
            "body": body,
            "tone": "app",
            "art": {"app": True},
            "actions": _кнопки(lang, *кнопки),
            "link": ОТКРЫТЬ + "home",
            **({"done": пуш("c_reset_cancelled", lang)} if свой else {}),
        }

    # ── От самого приложения: обложка — иконка, картинка — в развёрнутом ──

    if kind == "date_remind":
        символ = (ctx.get("symbol") or "").strip()
        return base | {
            "kicker": пуш("c_date", lang),
            "title": title,
            "body": body,
            "tone": "date",
            "art": {"app": True},
            "art_big": {"symbol": символ} if символ else {"app": True},
            # Вечер кино (TOG-129): в дате лежит ролик — напоминание ведёт
            # сразу в комнату с ним, а не в календарь.
            "actions": _кнопки(lang, ("join", "a_join", _экран_комнаты(ctx, "dates")) if ctx.get("src")
                               else ("open", "a_open", "dates")),
            "link": ОТКРЫТЬ + (_экран_комнаты(ctx, "dates") if ctx.get("src") else "dates"),
        }

    if kind == "evening":
        # Ту в недоумении (12.12.2026; был Ту в гамаке `art_act_rest`): владелец
        # «на вопрос можно просто Ту и вопросительные знаки».
        большая = _каталог(look, "art_act_puzzled")
        return base | {
            "kicker": пуш("c_evening", lang),
            "title": title,
            "body": body,
            "tone": "evening",
            "art": {"app": True},
            "art_big": _картинка(большая),
            "actions": _кнопки(lang, ("mood", "a_mood", "mood"), ("task", "a_task", "task")),
            "link": ОТКРЫТЬ + "mood",
        }

    if kind == "chest":
        # Сундук, что сейчас на экране сундука: в сезон — сезонный
        # (`chest_winter`, крон передаёт его `art_id`), иначе обычный
        # (`art_chest_idle2`, кадр покоя).
        большая = (_каталог(look, ctx["art_id"]) if ctx.get("art_id") else None) \
            or _каталог(look, "art_chest_idle2")
        return base | {
            "kicker": пуш("c_chest", lang),
            "title": title,
            "body": body,
            "tone": "chest",
            "art": {"app": True},
            "art_big": _картинка(большая),
            "actions": _кнопки(lang, ("chest", "a_chest", "chest")),
            "link": ОТКРЫТЬ + "chest",
        }

    # ── Свои уведомления приложения по расписанию (`NotifAlarm`): капсула,
    # праздник, «Ту скучает», приглашение. Собирает их приложение
    # (`push_cover.dart`), здесь — чтобы вид был один и сверялся примерами.

    if kind == "capsule":
        # Номер капсулы в ссылке: лента откроет именно её, а не начало ленты.
        экран = "memories" + (f"?capsule={ctx['capsule_id']}" if ctx.get("capsule_id") else "")
        return base | {
            "kicker": пуш("c_capsule", lang),
            "title": title,
            "body": body,
            "tone": "evening",
            "art": {"app": True},
            "art_big": {"symbol": "mail"},
            "actions": _кнопки(lang, ("open", "a_open_letter", экран)),
            "link": ОТКРЫТЬ + экран,
        }

    if kind == "celebration":
        # Годовщина — наградой «вместе N дней» из каталога, если есть; иначе торт.
        большая = _каталог(look, ctx["art_id"]) if ctx.get("art_id") else None
        return base | {
            "kicker": пуш("c_celebration", lang),
            "title": title,
            "body": body,
            "tone": "date",
            "art": {"app": True},
            "art_big": {"url": большая} if большая else {"symbol": "cake"},
            "actions": _кнопки(lang, ("open", "a_open", "home")),
            "link": ОТКРЫТЬ + "home",
        }

    if kind == "mascot_miss":
        # Грустный Ту в его наряде (макет): сцена покоя `idle_sad` и слои
        # надетых вещей для неё (`wear_under` — сзади, `wear_over` — спереди,
        # номера записей каталога; приложение берёт их из наряда, телефон
        # склеивает). Сцены нет — прежний грустный Ту без наряда.
        сцена = _каталог(look, "art_cloud_idle_sad")
        большая = _картинка(сцена or _каталог(look, "art_act_sad"))
        if сцена:
            снизу = [u for u in (_каталог(look, i) for i in (ctx.get("wear_under") or [])[:6]) if u]
            сверху = [u for u in (_каталог(look, i) for i in (ctx.get("wear_over") or [])[:6]) if u]
            if снизу:
                большая["under"] = снизу
            if сверху:
                большая["over"] = сверху
        return base | {
            "kicker": пуш("c_mascot", lang),
            "title": title,
            "body": body,
            "tone": "miss",
            "art": {"app": True},
            "art_big": большая,
            "actions": _кнопки(lang, ("open", "a_open", "home")),
            "link": ОТКРЫТЬ + "home",
        }

    if kind == "mood_lock":
        # Настроение на экране блокировки: котики «Моти» — кнопки, отметка
        # уходит прямо со шторки. Котика нет в наборе — нет и кнопки:
        # розовые рожицы запасного набора сюда не ставим.
        выбор = []
        for m in ctx.get("choices") or []:
            url = _моти(look, m.get("id"))
            if url:
                выбор.append({"id": m["id"], "label": str(m.get("label") or ""), "url": url})
        return base | {
            "kicker": пуш("c_mood", lang),
            "title": title or пуш("c_how_now", lang),
            "body": body,
            "tone": "mood",
            "art": _картинка(_моти(look, ctx.get("mood_id"))),
            "actions": [],
            "link": ОТКРЫТЬ + "mood",
            "moods": выбор,
        }

    if kind == "days":
        # Постоянная тихая плашка «N дней вместе»: иконка приложения, без
        # кнопок, в цветах темы человека (`accent`, если приложение их дало).
        акцент = _тон_темы(ctx.get("accent"))
        return base | {
            "kicker": пуш("c_days", lang),
            "title": title,
            "body": body,
            "tone": "app",
            "art": {"app": True},
            "actions": [],
            "link": ОТКРЫТЬ + "home",
            **({"accent": акцент} if акцент else {}),
        }

    if kind == "badge":
        # Значок в подарок от команды (спонсорам, помощникам): от приложения.
        return base | {
            "kicker": пуш("c_badge", lang),
            "title": title,
            "body": body,
            "tone": "gift",
            "art": {"app": True},
            "art_big": {"symbol": "workspace_premium"},
            "actions": _кнопки(lang, ("open", "a_open", "profile")),
            "link": ОТКРЫТЬ + "profile",
        }

    if kind == "invite":
        return base | {
            "kicker": пуш("c_invite", lang),
            "title": title,
            "body": body,
            "tone": "chat",
            "art": {"app": True},
            "art_big": _картинка(_каталог(look, "art_guide_wait")),
            "actions": _кнопки(lang, ("open", "a_open", "home")),
            "link": ОТКРЫТЬ + "home",
        }

    return None

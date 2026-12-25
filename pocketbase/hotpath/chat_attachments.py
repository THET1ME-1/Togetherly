"""Вложения сообщений чата (скрепка, 12.12.2026).

Колонка `chat_messages.attachments` (jsonb) хранит объект
`{"items": [...], "auto": bool}`; `auto` — текст сообщения поставлен
заглушкой «Фото» для старых сборок. Здесь — чистые функции без сети:
проверка того, что прислал телефон, текст пуша без подписи, обложка пуша и
файлы, которые надо убрать вместе с удалённым сообщением.

Зеркало модели — lib/models/chat_attachment.dart.
"""

import json
import re

from push_texts import пуш

ВИДЫ = {"photo", "video", "file", "audio", "song", "place", "live", "sticker"}
# Стикер (16.12.2026): одно вложение на сообщение. `sid` — наш стикер
# (`love`, `hello`…), у своего пусто и есть `url` картинки; `fx` — эффект на
# весь экран, с которым ушёл. Эффект без Плюса — у бесплатных всегда, у прочих
# только при первой отправке (`sticker_fx_tried.sql`), телефону не верим.
БЕСПЛАТНЫЕ_ЭФФЕКТЫ = {"laugh", "hello", "ok", "spoki"}
_ИМЯ_СТИКЕРА = re.compile(r"^[a-z][a-z0-9_]{0,23}$")
ПЛИТКИ = {"photo", "video"}
ПЛИТОК_МАКС = 10
ВСЕГО_МАКС = 20

# Поля и их тип: s — строка, i — целое, f — дробное.
ПОЛЯ = {
    "kind": "s", "url": "s", "thumb": "s", "blur": "s", "w": "i", "h": "i",
    "ms": "i", "size": "i", "name": "s", "mime": "s", "title": "s", "artist": "s",
    "cover": "s", "link": "s", "preview": "s", "lat": "f", "lng": "f", "addr": "s",
    "until": "i", "sid": "s", "fx": "s",
}
СТРОКА_МАКС = 2000
РАЗМЫТОЕ_МАКС = 4096

# Файлы пары — только из нашего хранилища: чужой адрес партнёр открыл бы
# мимо проверки прав, а голая ссылка наружу сделала бы из чата способ
# подсунуть что угодно. Песня и её обложка — внешние, это ссылки сервисов.
_НАШ = re.compile(r"^pb://media/([a-z0-9]{15})/[A-Za-z0-9_.\-]{1,200}$")
_ФАЙЛОВЫЕ = ("url", "thumb")


def _вложение(сырое) -> dict | None:
    if not isinstance(сырое, dict):
        return None
    вид = сырое.get("kind")
    if вид not in ВИДЫ:
        return None
    out: dict = {}
    for поле, тип in ПОЛЯ.items():
        if поле not in сырое or сырое[поле] in (None, ""):
            continue
        v = сырое[поле]
        if тип == "s":
            if not isinstance(v, str):
                return None
            предел = РАЗМЫТОЕ_МАКС if поле == "blur" else СТРОКА_МАКС
            if len(v) > предел:
                return None
        elif тип == "i":
            if isinstance(v, bool) or not isinstance(v, (int, float)):
                return None
            v = int(v)
        else:
            if isinstance(v, bool) or not isinstance(v, (int, float)):
                return None
            v = float(v)
        out[поле] = v
    if вид not in ("song",):
        for поле in _ФАЙЛОВЫЕ:
            if поле in out and not _НАШ.match(out[поле]):
                return None
    if вид == "sticker":
        # Наш стикер — по имени, свой — по своей картинке; имена — только
        # латиница: они идут в ключи каталога и в проигрыватель эффекта.
        for поле in ("sid", "fx"):
            if поле in out and not _ИМЯ_СТИКЕРА.match(out[поле]):
                return None
        if not out.get("sid") and not out.get("url"):
            return None
    else:
        out.pop("sid", None)
        out.pop("fx", None)
    return out


def valid_attachments(сырое) -> dict | None:
    """Что записать в колонку, или None — отказ (400).

    Пусто — пустой список. Лишние ключи вложения отбрасываются, незнакомый
    вид, больше 10 плиток или чужая ссылка на файл — отказ целиком.
    """
    if сырое is None or сырое == "":
        return {"items": []}
    if isinstance(сырое, str):
        try:
            сырое = json.loads(сырое)
        except ValueError:
            return None
    if isinstance(сырое, list):
        сырое = {"items": сырое}
    if not isinstance(сырое, dict) or not isinstance(сырое.get("items", []), list):
        return None
    items = []
    плиток = 0
    for e in сырое.get("items", []):
        a = _вложение(e)
        if a is None:
            return None
        if a["kind"] in ПЛИТКИ:
            плиток += 1
        items.append(a)
    if плиток > ПЛИТОК_МАКС or len(items) > ВСЕГО_МАКС:
        return None
    # Стикер — всегда один и без соседей.
    if any(a["kind"] == "sticker" for a in items) and len(items) != 1:
        return None
    out: dict = {"items": items}
    if сырое.get("auto") is True and items:
        out["auto"] = True
    # «Спрятать»: кадры у партнёра размыты до касания. Без кадров не нужно.
    if сырое.get("spoiler") is True and плиток:
        out["spoiler"] = True
    return out


def strip_paid_fx(проверенные: dict, можно: bool) -> dict:
    """Платный эффект стикера снимается, если человеку он не положен (нет
    Плюса и первый бесплатный раз потрачен): стикер уходит живым Ту без эффекта.

    Бесплатные (`БЕСПЛАТНЫЕ_ЭФФЕКТЫ`) остаются у всех. Правит на месте и
    отдаёт то же.
    """
    if можно:
        return проверенные
    for a in проверенные.get("items") or []:
        if a.get("kind") == "sticker" and a.get("fx") and a["fx"] not in БЕСПЛАТНЫЕ_ЭФФЕКТЫ:
            a.pop("fx", None)
    return проверенные


def _список(вложения) -> list:
    if isinstance(вложения, str):
        try:
            вложения = json.loads(вложения)
        except ValueError:
            return []
    if isinstance(вложения, dict):
        вложения = вложения.get("items")
    return [a for a in (вложения or []) if isinstance(a, dict)]


def attachments_push_text(вложения, язык: str = "") -> str:
    """Текст пуша, когда подписи нет: «Фото», «Альбом · 3», «Файл: …»."""
    items = _список(вложения)
    if not items:
        return ""
    плитки = [a for a in items if a.get("kind") in ПЛИТКИ]
    if len(плитки) > 1:
        return пуш("att_album", язык, count=str(len(плитки)))
    a = items[0]
    вид = a.get("kind")
    if вид == "photo":
        return пуш("att_photo", язык)
    if вид == "video":
        return пуш("att_video", язык)
    if вид == "file":
        return пуш("att_file", язык, name=a.get("name") or "")
    if вид == "audio":
        return пуш("att_audio", язык, name=a.get("title") or a.get("name") or "")
    if вид == "song":
        title = a.get("title") or ""
        if a.get("artist"):
            title = f"{title} — {a['artist']}"
        return пуш("att_song", язык, title=title)
    if вид == "place":
        if a.get("title"):
            return пуш("att_place", язык, title=a["title"])
        return пуш("att_place_bare", язык)
    if вид == "live":
        return пуш("att_live", язык)
    if вид == "sticker":
        return пуш("att_sticker", язык)
    return ""


def attachments_cover_photo(вложения) -> str:
    """Картинка для обложки пуша: миниатюра первой плитки. У «Спрятать»
    картинки нет: пуш виден на экране блокировки, а снимок отправитель
    прятал даже от случайного взгляда в чате."""
    if isinstance(вложения, str):
        try:
            вложения = json.loads(вложения)
        except ValueError:
            return ""
    if isinstance(вложения, dict) and вложения.get("spoiler"):
        return ""
    for a in _список(вложения):
        if a.get("kind") in ПЛИТКИ:
            return a.get("thumb") or (a.get("url") if a.get("kind") == "photo" else "") or ""
    return ""


# ── «Медиа чата»: вкладки, счёт, месяцы ──
# Вкладка → виды вложений. Голосовые — не вложения, а свои колонки
# сообщения, их считает отдельный запрос.
ВКЛАДКИ = {
    "visual": ["photo", "video"],
    "file": ["file"],
    "music": ["song", "audio"],
    "voice": [],
    "places": ["place", "live"],
}

# Счёт по видам: число вложений и вес. Частичный индекс по (group_id, ts)
# с attachments IS NOT NULL держит запрос на строках со вложениями.
СЧЁТ_ВИДОВ = (
    "SELECT a->>'kind', count(*), coalesce(sum(CASE WHEN jsonb_typeof(a->'size') = 'number' "
    "THEN (a->>'size')::bigint ELSE 0 END), 0) "
    "FROM chat_messages m, jsonb_array_elements(m.attachments->'items') a "
    "WHERE m.group_id = $1 AND m.attachments IS NOT NULL AND NOT m.deleted "
    "GROUP BY 1"
)
СЧЁТ_ГОЛОСОВЫХ = (
    "SELECT count(*) FROM chat_messages WHERE group_id = $1 AND voice_url <> '' AND NOT deleted"
)
# Месяцы по вкладкам — в поясе человека ($2, IANA), чтобы декабрьское фото в
# полночь 1 января не ушло в январь.
СЧЁТ_МЕСЯЦЕВ = (
    "SELECT CASE WHEN a->>'kind' IN ('photo','video') THEN 'visual' "
    "WHEN a->>'kind' IN ('song','audio') THEN 'music' "
    "WHEN a->>'kind' IN ('place','live') THEN 'places' ELSE a->>'kind' END, "
    "to_char(to_timestamp(m.ts / 1000) AT TIME ZONE $2, 'YYYY-MM'), count(*), "
    "coalesce(sum(CASE WHEN jsonb_typeof(a->'size') = 'number' "
    "THEN (a->>'size')::bigint ELSE 0 END), 0) "
    "FROM chat_messages m, jsonb_array_elements(m.attachments->'items') a "
    "WHERE m.group_id = $1 AND m.attachments IS NOT NULL AND NOT m.deleted "
    "GROUP BY 1, 2"
)


def tab_kinds(вкладка: str) -> list[str]:
    return list(ВКЛАДКИ.get(вкладка, []))


def media_stats_json(строки_видов, голосовых: int, месяцы) -> dict:
    """Ответ `/api/chat/media-stats`: вкладки `{n, bytes}`, всего байт и
    месяцы каждой вкладки свежими сверху."""
    по_виду = {str(k): (int(n), int(b)) for k, n, b in строки_видов}
    tabs = {}
    for вкладка, виды in ВКЛАДКИ.items():
        n = sum(по_виду.get(v, (0, 0))[0] for v in виды)
        b = sum(по_виду.get(v, (0, 0))[1] for v in виды)
        tabs[вкладка] = {"n": n, "bytes": b}
    tabs["voice"] = {"n": int(голосовых), "bytes": 0}
    months: dict[str, list] = {k: [] for k in ВКЛАДКИ}
    for вкладка, месяц, n, b in месяцы:
        if вкладка in months:
            months[вкладка].append({"month": str(месяц), "n": int(n), "bytes": int(b)})
    for v in months.values():
        v.sort(key=lambda m: m["month"], reverse=True)
    return {"tabs": tabs, "bytes": sum(t["bytes"] for t in tabs.values()), "months": months}


# Держит ли файл `media` ($2) живое сообщение чата пары ($1). Спрашивает
# хук PocketBase перед удалением записи `media`: «В воспоминания» кладёт в
# запись ту же ссылку, и удаление воспоминания иначе стёрло бы фото в чате.
ФАЙЛ_В_ЧАТЕ = (
    "SELECT EXISTS (SELECT 1 FROM chat_messages WHERE group_id = $1 "
    "AND attachments IS NOT NULL AND NOT deleted "
    "AND attachments::text LIKE '%pb://media/' || $2 || '/%')"
)

# Какие из номеров `media` ($2) держат живые воспоминания пары ($1): их
# файлы при удалении сообщения остаются.
ФАЙЛЫ_В_ВОСПОМИНАНИЯХ = (
    "SELECT n FROM unnest($2::text[]) AS n WHERE EXISTS ("
    "SELECT 1 FROM memories m WHERE m.group_id = $1 AND NOT coalesce(m.deleted, false) "
    "AND m.data::text LIKE '%pb://media/' || n || '/%')"
)


def attachments_media_ids(вложения) -> list[str]:
    """Номера записей `media`, которые уходят вместе с сообщением."""
    out: list[str] = []
    for a in _список(вложения):
        if a.get("kind") == "song":
            continue
        for поле in _ФАЙЛОВЫЕ:
            m = _НАШ.match(a.get(поле) or "")
            if m and m.group(1) not in out:
                out.append(m.group(1))
    return out

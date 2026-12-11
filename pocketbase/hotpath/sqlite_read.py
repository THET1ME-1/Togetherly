"""Чтение коллекций PocketBase прямо из его SQLite (hotpath, 19.10.2026).

Для коллекций, которые пишут хуки PocketBase, а люди только читают: hotpath
отвечает на чтение своим соединением к той же базе и не стоит в очереди пула
PocketBase. Записи остаются за PocketBase. Ответ собирается по схеме
коллекции (`_collections.fields`), как его собрал бы сам PocketBase.
"""

import json
import re
import time


# Хвост ответа списка PocketBase: записи идут первыми, число страниц последним.
_PB_LIST_TAIL = re.compile(
    rb'\],("page":\d+,"perPage":\d+,"totalItems":-?\d+,"totalPages":-?\d+)\}\s*\Z')


def meta_first(body: bytes) -> bytes:
    """Ответ списка PocketBase с page, perPage, totalItems, totalPages ДО items.

    Сборка 1.45.0 (278) ищет `totalPages` только в первых 256 байтах ответа, и
    без этого каталог у неё не обновлялся ни разу (01.12.2026). Ответ не
    разбирается целиком: хвост с числами переносится вперёд, записи копируются
    как есть. Всё, что не похоже на список PocketBase, остаётся без изменений.
    """
    if not body.startswith(b'{"items":['):
        return body
    tail = _PB_LIST_TAIL.search(body, max(0, len(body) - 200))
    if tail is None:
        return body
    return b'{' + tail.group(1) + b',"items":' + body[9:tail.start() + 1] + b'}'


class FieldsCache:
    """Поля коллекций для ответов из SQLite, перечитываются раз в `ttl` секунд.

    Схему hotpath читал один раз при запуске, и поле, заведённое позже, в
    ответы не попадало до перезапуска: 28.11.2026 так пропали из своего
    профиля поля вечернего напоминания, и сверка выбора на телефоне увидела
    бы пустой сервер. Чтение `_collections` стоит доли миллисекунды, раз в
    минуту — даром.
    """

    def __init__(self, names, ttl: float = 60.0, clock=time.monotonic):
        self.names, self.ttl, self.clock = list(names), ttl, clock
        self._at: float | None = None
        self._meta: dict[str, tuple[str, dict]] = {}

    def _stale(self, now: float) -> bool:
        return self._at is None or now - self._at >= self.ttl

    def get(self, db, lock, name: str) -> tuple[str, dict]:
        now = self.clock()
        if self._stale(now):
            with lock:
                # Пока ждали замок, схему мог перечитать другой поток.
                if self._stale(now):
                    try:
                        self._meta = {n: load_fields(db, n) for n in self.names}
                    except Exception:
                        # Коллекцию правят прямо сейчас — работаем по прежней
                        # схеме, а не роняем каждый ответ. Без неё (запуск)
                        # ошибку видно сразу.
                        if not self._meta:
                            raise
                    self._at = now
        return self._meta[name]


class ReadyCache:
    """Готовые ответы общедоступного списка по строке запроса.

    Ответ один на всех, поэтому собирается раз в `ttl` секунд. Колонки
    времени правки у каталога нет, сверять версию не с чем: срок и есть
    граница свежести. Ключей не больше `limit`, иначе кэш раздули бы
    случайные запросы.
    """

    def __init__(self, ttl: float = 30.0, limit: int = 64):
        self.ttl, self.limit = ttl, limit
        self._items: dict[str, tuple[float, bytes]] = {}

    def __len__(self):
        return len(self._items)

    def get(self, key: str, now: float):
        hit = self._items.get(key)
        if hit is None or hit[0] <= now:
            return None
        return hit[1]

    def put(self, key: str, body: bytes, now: float):
        if key not in self._items and len(self._items) >= self.limit:
            self._items = {k: v for k, v in self._items.items() if v[0] > now}
            if len(self._items) >= self.limit:
                self._items.clear()
        self._items[key] = (now + self.ttl, body)


def load_fields(db, name: str) -> tuple[str, dict]:
    """id коллекции и её поля: имя -> (тип, «много значений»).

    Скрытые поля (`hidden`) PocketBase не отдаёт никому, кроме суперюзера,
    поэтому их тут нет вовсе: `serialize` пропускает всё, чего нет в карте.
    """
    collection_id, raw = db.execute(
        "SELECT id, fields FROM _collections WHERE name = ?", (name,)).fetchone()
    fields = {}
    for f in json.loads(raw):
        if f.get("hidden"):
            continue
        multi = f.get("type") in ("file", "relation", "select") and int(
            f.get("maxSelect") or 1) > 1
        fields[f["name"]] = (f.get("type") or "text", multi)
    return collection_id, fields


def _number(v):
    if v is None or v == "":
        return 0
    v = float(v)
    return int(v) if v.is_integer() else v


def _value(kind: str, multi: bool, v):
    if kind == "number":
        try:
            return _number(v)
        except (TypeError, ValueError):
            return 0
    if kind == "bool":
        # Значение, вписанное руками мимо PocketBase, бывает строкой 'false'.
        if isinstance(v, str):
            return v.strip().lower() in ("1", "true")
        return bool(v)
    if kind == "json":
        if v is None or (isinstance(v, str) and not v.strip()):
            return None
        if not isinstance(v, str):
            return v
        try:
            return json.loads(v)
        except ValueError:
            return v  # битое значение отдаём как есть, а не роняем ответ
    if multi:
        if v is None or v == "":
            return []
        parsed = json.loads(v) if isinstance(v, str) else v
        return parsed if isinstance(parsed, list) else [parsed]
    # Текст, даты, одиночные файл, связь и выбор: у PocketBase всегда строка.
    return "" if v is None else str(v)


def serialize(row, names: list, fields: dict, collection_id: str, name: str) -> dict:
    """Строку SQLite в запись ответа PocketBase."""
    out = {"collectionId": collection_id, "collectionName": name}
    for column, v in zip(names, row):
        if column not in fields:
            continue  # скрытое поле или колонка вне схемы коллекции
        kind, multi = fields[column]
        out[column] = _value(kind, multi, v)
    return out


def _hide_from_others(fields: dict, uid: str, where: list, args: list):
    """Убранный с полки подарок (`hidden`) видит только его получатель.

    То же правило стоит в listRule и viewRule коллекции `gifts` у PocketBase.
    У коллекции без такого поля ничего не меняется.
    """
    if "hidden" not in fields or "recipient_uid" not in fields:
        return
    where.append("(IFNULL(hidden, 0) = 0 OR recipient_uid = ?)")
    args.append(uid)


def build_get(table: str, fields: dict, rid: str, groups: frozenset, scope: str,
              uid: str = ""):
    """SELECT одной записи по номеру с теми же правилами, что у списка.

    None — запись человеку не видна при любом номере (без пары, чужой профиль).
    """
    if scope == "public":
        return f"SELECT * FROM {table} WHERE id = ?", [rid]
    if scope == "self":
        if not uid or rid != uid:
            return None
        return f"SELECT * FROM {table} WHERE id = ?", [rid]
    if not groups:
        return None
    marks = ", ".join("?" for _ in groups)
    where = ["id = ?", f"group_id IN ({marks})"]
    args = [rid, *sorted(groups)]
    _hide_from_others(fields, uid, where, args)
    return f"SELECT * FROM {table} WHERE {' AND '.join(where)}", args


def build_list(table: str, fields: dict, conds: list, groups: frozenset, sort: str,
               page: int, per_page: int, sortable: set, scope: str = "group",
               uid: str = ""):
    """SELECT и COUNT для списка.

    `conds` — разобранный фильтр: (поле, оператор SQL, значение). При
    `scope="group"` пары человека ставятся всегда, даже когда клиент прислал
    свой `group_id`: забытое условие отдало бы чужие записи. `scope="public"`
    — пустое правило PocketBase (каталог): видно всем. `scope="self"` —
    правило `id = @request.auth.id` (профиль): только своя запись.
    """
    if (scope == "group" and not groups) or (scope == "self" and not uid):
        return ("SELECT * FROM " + table + " WHERE 0", [],
                "SELECT COUNT(*) FROM " + table + " WHERE 0", [])
    where, args = [], []
    for field, op, val in conds:
        kind, _ = fields.get(field, ("text", False))
        if kind == "number" and isinstance(val, str):
            try:
                val = float(val)
            except ValueError:
                pass
        if kind == "bool":
            val = 1 if val in (True, "true") else 0
            # Пустое булево PocketBase читает как false: без IFNULL условие
            # `hidden != true` теряло бы записи, где поля ещё нет.
            field = f"IFNULL({field}, 0)"
        if op == "~":
            where.append(f"{field} LIKE ?")
            val = f"%{val}%"
        else:
            where.append(f"{field} {op} ?")
        args.append(val)
    if scope == "group":
        marks = ", ".join("?" for _ in groups)
        where.append(f"group_id IN ({marks})")
        args.extend(sorted(groups))
        _hide_from_others(fields, uid, where, args)
    elif scope == "self":
        where.append("id = ?")
        args.append(uid)

    keys = []
    for k in (sort or "").split(","):
        k = k.strip()
        name = k.lstrip("+-")
        if name in sortable:
            keys.append(f"{name} {'DESC' if k.startswith('-') else 'ASC'}")
    # Сортировка ровно та, что просили: без `sort` PocketBase отдаёт записи в
    # естественном порядке базы, своя добавка разошлась бы с ним на первой же
    # странице («число подарков» с perPage=1).
    order = f" ORDER BY {', '.join(keys)}" if keys else ""
    where_sql = " AND ".join(where) or "1"
    sql = (f"SELECT * FROM {table} WHERE {where_sql}{order} "
           f"LIMIT {int(per_page)} OFFSET {(int(page) - 1) * int(per_page)}")
    return sql, args, f"SELECT COUNT(*) FROM {table} WHERE {where_sql}", list(args)

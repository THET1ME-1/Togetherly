#!/usr/bin/env python3
"""Выдаёт Togetherly+ по письмам lava.top об успешной продаже.

Зачем это вообще. Витринные покупки lava вебхуков не порождают: уведомления
приходят только на счета, созданные через API. Отчётные эндпоинты витрину
тоже не показывают. Единственный след такой покупки — письмо продавцу
«успешная продажа», где есть и почта покупателя, и название товара. Его и
разбираем.

Что делает за один проход:

1. берёт непрочитанные письма от lava.top за последние сутки;
2. вытаскивает почту покупателя и название товара;
3. отдаёт продажу роуту `/api/lava/webhook` — тому самому, что принимает
   настоящие вебхуки;
4. вешает на письмо метку, чтобы второй раз не трогать.

Разбирать письмо и выдавать Плюс своими руками скрипт больше не пытается.
Раньше он умел ровно половину дела: аккаунт с почтой покупки нашёлся — Плюс
выдан, не нашёлся — письмо висит непрочитанным вечно. А платят регулярно с
другого адреса: рабочего, семейного, `mail.ru` вместо `gmail.com`. Роут этот
случай знает и заводит код, который бот @SnTAppsBot отдаёт по почте покупки.
Заодно исчезла нужда в суперюзере: роут пускают по ключу.

Запуск раз в пять минут по таймеру. Ошибки не глотает: непонятое письмо
остаётся непрочитанным и попадает в журнал.
"""

from __future__ import annotations

import hashlib
import html
import json
import os
import re
import sys
import time
import email
import email.header
import email.utils
import imaplib
import urllib.parse
import urllib.request
from datetime import datetime, timezone

PB = os.environ.get("PB_URL", "http://127.0.0.1:8090")
LOG = os.environ.get("LAVA_MAIL_LOG", "/var/log/lava_mail_watch.log")
LABEL = "TogetherlyPlusGranted"

# Письма, которые скрипт разобрать не берётся: товар незнакомый, а гадать по
# названию нельзя. Метка снимает их с потока и оставляет на виду в почте —
# раньше такое письмо получало общую метку и покупка терялась молча.
LABEL_HAND = "TogetherlyNeedsHand"

# Названия товаров, за которые полагается Плюс. Пакеты монет сюда не входят:
# их выдаёт свой роут, и путать эти пути нельзя.
PLUS_PRODUCTS = ("togetherly+", "togetherly plus")

# Куда отдаём разобранную продажу. Это тот самый роут, который принимает
# настоящие вебхуки lava.top (`pb_hooks/lava.pb.js`): один путь на оба входа,
# иначе покупка с витрины и покупка по счёту расходятся в поведении.
HOOK = os.environ.get("LAVA_HOOK_URL", f"{PB}/api/lava/webhook")
HOOK_KEY = os.environ.get("LAVA_WEBHOOK_KEY", "")

# Идентификатор товара Togetherly+ на lava.top. В письме его нет — там одно
# название, — поэтому подставляем сами: роут узнаёт товар только по uuid.
# Пересоздадут товар — поменять здесь и в хуке.
PLUS_SKU = (os.environ.get("LAVA_PLUS_SKU")
            or "ec861b44-a4b7-49e3-aa0e-e4608abdb0f0").strip().lower()

# Элементы каталога, которые продаются на витрине lava: слово из названия
# товара → uuid товара (роут знает его в `FEATURE_SKUS` хука `lava.pb.js`).
# До 27.11.2026 их здесь не было, и покупка «Моти» 19.11 ушла в папку
# «руками» и неделю висела невыданной (обращение 680). Новый платный пак на
# витрине — строка здесь и две строки в `FEATURE_SKUS`.
CATALOG_PRODUCTS = {
    "моти": "a3752660-488e-495e-a67b-ed1e4f6ad877",
}

# Fern устроен иначе: сервера у приложения нет и аккаунтов тоже, Pro открывает
# подписанный ключ. Поэтому продажа Fern уходит не в PocketBase, а в вебхук
# бота @SnTAppsBot — там она ложится в `purchases.db`, и покупатель забирает
# ключ по почте заказа. Витринные покупки lava вебхуков не шлют, так что этот
# разбор писем для Fern не запасной путь, а единственный.
FERN_PRODUCTS = ("fern",)
FERN_SKU = (os.environ.get("LAVA_FERN_SKU")
            or "34586da0-fa77-4b5d-a080-e183e7ea8803").strip().lower()
BOT_HOOK = os.environ.get("SNT_BOT_HOOK", "http://127.0.0.1:8091/lava")
BOT_ENV = os.environ.get("SNT_BOT_ENV", "/etc/snt-bot.env")

# Stowa (с 08.12.2026): подписка «Stowa Sync» на витрине lava. Витринная
# покупка вебхука не шлёт, а подписку человек получает, войдя в Stowa почтой
# покупки, — поэтому продажа уходит серверу Stowa (`/v1/billing/lava/sale`),
# он заводит аккаунт на эту почту или продлевает подписку. Пароль — тот же
# Basic, что у вебхука lava сервера Stowa, читается из его .env.
STOWA_PRODUCTS = ("stowa",)
# Товар-подписка кабинета общий у Stowa Sync и Wallet+. Письмо с его названием
# тоже идёт серверу Stowa: тот найдёт у lava подписку «Stowa Sync» этой почты,
# а не найдёт — ответит «чужое», и письмо уйдёт в папку «руками», как прежде.
SHARED_SUBSCRIPTION = "subscription togetherly-store"
STOWA_HOOK = os.environ.get("STOWA_SALE_URL", "http://127.0.0.1:8792/v1/billing/lava/sale")
STOWA_ENV = os.environ.get("STOWA_ENV", "/opt/stowa-sync/.env")

EMAIL_RE = re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+")
MONEY_RE = re.compile(r"поступила сумма ([A-Z]{3}) ([0-9]+(?:[.,][0-9]+)?)")
# Письмо вида с 12.12.2026: «Продукт: … Тариф: … Покупатель: почта Стоимость: RUB 900».
NEW_SALE_RE = re.compile(
    r"Продукт:\s*(?P<product>.+?)\s*Тариф:.*?Покупатель:\s*(?P<buyer>[\w.+-]+@[\w-]+\.[\w.-]+?)\.?\s+Стоимость:")
NEW_MONEY_RE = re.compile(r"Стоимость:\s*([A-Z]{3})\s*([0-9]+(?:[.,][0-9]+)?)")


def describe(exc: BaseException) -> str:
    """Ошибка одной строкой, вместе с телом ответа.

    Голый `<HTTPError 400>` в журнале не говорит ничего: под ним прячется и
    протухший refresh-token, и отвергнутый запрос Gmail. Шесть таких сбоев за
    двое суток разбирать было не по чему.
    """
    body = ""
    url = getattr(exc, "url", "") or getattr(exc, "filename", "") or ""
    read = getattr(exc, "read", None)
    if callable(read):
        try:
            body = read().decode("utf-8", "replace")[:400].strip()
        except Exception:                           # noqa: BLE001
            body = ""
    if body or url:
        return f"{exc!r} {url} {body}".strip()
    return repr(exc)


def log(msg: str) -> None:
    line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}"
    print(line, flush=True)
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except OSError:
        pass



# ── почта ────────────────────────────────────────────────────────────────

# Ящик на своём сервере. Раньше письма читались из gmail через Gmail API и
# отдельный refresh-token со `gmail.modify`; после переезда на Stalwart тот
# путь не нужен, и вместе с ним ушла зависимость от гугловых токенов.
IMAP_HOST = os.environ.get("LAVA_IMAP_HOST", "mail.togetherly.day")
IMAP_USER = os.environ.get("LAVA_IMAP_USER", "finance@togetherly.day")
IMAP_PASS = os.environ.get("LAVA_IMAP_PASS", "")

# Метки gmail стали папками: разобранное уезжает из «Входящих», и повтор
# исключён самим фактом переноса, без отдельного признака на письме.
BOX_DONE = LABEL
BOX_HAND = LABEL_HAND
# Спам разбирается наравне со «Входящими»: 21.08.2026 письмо об оплате
# пролежало там семь с половиной часов, и всё это время человек, заплативший
# за Плюс, его не получал.
BOX_JUNK = "Junk Mail"


def imap_connect() -> imaplib.IMAP4_SSL:
    if not IMAP_PASS:
        raise RuntimeError("LAVA_IMAP_PASS не задан")
    box = imaplib.IMAP4_SSL(IMAP_HOST, 993, timeout=30)
    box.login(IMAP_USER, IMAP_PASS)
    for folder in (BOX_DONE, BOX_HAND):
        box.create(folder)          # уже есть — сервер ответит NO, это не беда
    return box


def recent_ids(box: imaplib.IMAP4_SSL) -> list[bytes]:
    """Письма lava за двое суток. Разобранные тут не появятся: они в папках."""
    since = time.strftime("%d-%b-%Y", time.gmtime(time.time() - 2 * 86400))
    typ, data = box.search(None, f'(SINCE {since})')
    if typ != "OK":
        return []
    return data[0].split()


def message_text(msg: email.message.Message) -> str:
    """Текст письма из всех частей: lava шлёт html, иногда с plain рядом."""
    out = []
    for part in msg.walk():
        if part.get_content_maintype() != "text":
            continue
        payload = part.get_payload(decode=True) or b""
        charset = part.get_content_charset() or "utf-8"
        out.append(payload.decode(charset, "replace"))
    text = "\n".join(out)
    text = re.sub(r"<[^>]+>", " ", text)          # теги долой, ссылки остаются
    return html.unescape(text)


def sender_of(msg: email.message.Message) -> str:
    raw = msg.get("From", "")
    return str(email.header.make_header(email.header.decode_header(raw))).lower()


def move(box: imaplib.IMAP4_SSL, num: bytes, folder: str) -> None:
    """Переносим разобранное письмо в папку.

    У Stalwart есть команда MOVE, но старые серверы её не знают, поэтому при
    отказе повторяем вручную: копия, пометка на удаление, expunge.
    """
    try:
        typ, _ = box.uid("MOVE", num, folder) if False else box.copy(num, folder)
    except Exception:                               # noqa: BLE001
        typ = "NO"
    if typ != "OK":
        log(f"письмо {num.decode()}: не удалось положить в {folder}")
        return
    box.store(num, "+FLAGS", "\\Deleted")
    box.expunge()


# ── продажа серверному роуту ─────────────────────────────────────────────

def sale_payload(email: str, product: str, amount: str | None = None,
                 order: str | None = None, sku: str = PLUS_SKU) -> dict:
    """Уведомление в том виде, в каком его прислала бы сама lava.top.

    Роут ищет поля по всему дереву и товар опознаёт по uuid, поэтому форма
    вложенности значения не имеет, а название товара едет справочно — по нему
    видно в журналах PocketBase, откуда взялась запись.

    Номер заказа — из Message-ID письма: номера заказа в письме lava нет, а без
    него роут ключует продажу по почте и товару, и вторая покупка с той же
    почты считалась повтором (08.11.2026, 900 ₽ потерялись). Тот же Message-ID
    даёт тот же номер, так что повторный разбор письма Плюс дважды не выдаст.
    """
    payload = {
        "status": "success",
        "buyerEmail": email,
        "source": "lava-mail-watch",
        "product": {"id": sku, "title": product},
        "amount": amount,
    }
    if order:
        payload["contractId"] = "mail-" + hashlib.sha1(order.strip().encode()).hexdigest()[:20]
    return payload


# ── повторные письма lava ────────────────────────────────────────────────
#
# lava шлёт на одну продажу одинаковые письма: пачкой в пределах пары минут и
# дальше ровно раз в час (13.10.2026 — 20 писем на одну покупку). Номера
# продажи в письме нет, а тела двух настоящих покупок с одной почты тоже
# совпадают байт в байт (08.11.2026), так что повтор узнаётся только по
# времени. Покупку ровно через целое число часов примем за повтор — это
# редкость, такой человек напишет; без правила же каждое повторное письмо
# выдавало бы новый Плюс.
SEEN = os.environ.get("LAVA_MAIL_SEEN", "/opt/lava_mail_seen.json")
RESEND_SLACK = 180          # секунд: пачка и разброс часового повтора
RESEND_SPAN = 26 * 3600     # дольше этого lava не повторяет


def is_resend(earlier: list[float], ts: float) -> bool:
    """Письмо с тем же телом в момент ts — повтор одной из прошлых продаж?"""
    for p in earlier:
        gap = ts - p
        if gap < 0 or gap > RESEND_SPAN:
            continue
        off = gap % 3600
        if gap <= RESEND_SLACK or off <= RESEND_SLACK or off >= 3600 - RESEND_SLACK:
            return True
    return False


def fingerprint(text: str) -> str:
    return hashlib.sha1(re.sub(r"\s+", " ", text).strip().encode()).hexdigest()[:20]


def mail_ts(msg: email.message.Message) -> float:
    try:
        return email.utils.parsedate_to_datetime(msg.get("Date")).timestamp()
    except Exception:                                   # noqa: BLE001
        return time.time()


def load_seen() -> dict:
    try:
        with open(SEEN) as f:
            data = json.load(f)
    except (OSError, ValueError):
        return {}
    edge = time.time() - 3 * 86400
    return {k: [t for t in v if t > edge] for k, v in data.items() if any(t > edge for t in v)}


def save_seen(seen: dict) -> None:
    tmp = SEEN + ".tmp"
    with open(tmp, "w") as f:
        json.dump(seen, f)
    os.replace(tmp, SEEN)


def push_sale(payload: dict) -> dict:
    """Отдаёт продажу роуту. Ответ разбирает [verdict]."""
    req = urllib.request.Request(
        HOOK, data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json", "X-Api-Key": HOOK_KEY})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.load(r)


def verdict(answer: dict) -> tuple[str, bool]:
    """Строка для журнала и можно ли метить письмо разобранным.

    Метим всё, что роут принял: и прямую выдачу, и заведённый код, и повтор.
    Не метим то, чего роут не понял, — такое письмо должен увидеть человек.
    """
    if not answer.get("ok"):
        return f"роут отказал: {answer}", False
    if answer.get("skipped"):
        return f"роут не взял товар: {answer['skipped']}", False
    if answer.get("repeated"):
        return "эта продажа уже разобрана раньше", True
    if answer.get("direct"):
        if answer.get("plus"):
            return "Плюс выдан аккаунту с той же почтой", True
        if answer.get("feature"):
            return f"открыто владение {answer['feature']}", True
        return f"начислено монет: {answer.get('credited')}", True
    return ("аккаунта с почтой покупки нет — заведён код, "
            "бот отдаст его по этой же почте"), True


def bot_key() -> str:
    """Секрет вебхука бота. Читаем из его env-файла: вторая копия секрета
    однажды разойдётся с первой."""
    key = os.environ.get("SNT_WEBHOOK_KEY", "")
    if key:
        return key
    try:
        with open(BOT_ENV, encoding="utf-8") as f:
            for line in f:
                if line.startswith("SNT_WEBHOOK_KEY="):
                    return line.split("=", 1)[1].strip().strip('"\'')
    except OSError as err:                          # noqa: BLE001
        log(f"ключ вебхука бота не прочитан: {describe(err)}")
    return ""


def is_fern(product: str | None) -> bool:
    low = (product or "").lower()
    return any(p in low for p in FERN_PRODUCTS)


def fern_order(buyer: str) -> str:
    """Номер заказа, которого в письме нет. Fern Pro покупают один раз, поэтому
    номер выводим из почты и товара: повтор письма попадёт в тот же заказ, и
    второго ключа не будет."""
    body = hashlib.sha1(f"{FERN_SKU}:{buyer.lower()}".encode()).hexdigest()[:12]
    return f"LAVAMAIL-{body}"


def fern_payload(buyer: str, product: str, amount: str | None = None) -> dict:
    """Продажа в том виде, в каком её прислала бы lava.top боту."""
    return {
        "status": "success",
        "contractId": fern_order(buyer),
        "buyerEmail": buyer,
        "source": "lava-mail-watch",
        "product": {"id": FERN_SKU, "title": product},
        "amount": amount,
    }


def push_fern(payload: dict) -> str:
    """Отдаёт продажу боту. Ответ — «ok», «ignored» или «unknown product»."""
    req = urllib.request.Request(
        BOT_HOOK, data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json", "X-Api-Key": bot_key()})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read().decode().strip()


def is_stowa(product: str | None) -> bool:
    """Продажа, которую решает сервер Stowa: Stowa в названии или общий товар-подписка."""
    low = (product or "").lower()
    return any(p in low for p in STOWA_PRODUCTS) or SHARED_SUBSCRIPTION in low


# Кто подтверждает подпись письма: наш почтовый сервер ставит свой
# Authentication-Results самым верхним при доставке, подделать его письмом
# нельзя (свой заголовок отправителя окажется ниже).
MAIL_AUTHSERV = os.environ.get("LAVA_MAIL_AUTHSERV", "mail.togetherly.day")


def lava_signed(msg: email.message.Message) -> bool:
    """Письмо правда от lava: отправитель на lavatop.app, и наш сервер при
    доставке подтвердил подпись DKIM lavatop.app. На этот ящик пересылается и
    support@stowa.work, так что письмо со словом «lava» в тексте написать может
    кто угодно, а подписка Stowa выдаётся по нему без человека."""
    if not re.search(r"@lavatop\.app>?$", sender_of(msg).strip()):
        return False
    results = msg.get_all("Authentication-Results") or []
    if not results:
        return False
    top = " ".join(str(results[0]).split()).lower()
    return top.startswith(MAIL_AUTHSERV) and "dkim=pass header.d=lavatop.app" in top


def stowa_basic() -> str:
    """Пароль вебхука lava сервера Stowa: base64 «логин:пароль» из его .env."""
    try:
        with open(STOWA_ENV, encoding="utf-8") as f:
            for line in f:
                if line.startswith("STOWA_LAVA_BASIC="):
                    return line.split("=", 1)[1].strip().strip('"\'')
    except OSError as err:                          # noqa: BLE001
        log(f"пароль Stowa не прочитан: {describe(err)}")
    return ""


def parse_money(text: str) -> tuple[str | None, str | None]:
    """Валюта и сумма из «На ваш баланс поступила сумма RUB 749» — цена до
    удержания lava, по ней сервер Stowa узнаёт тариф."""
    flat = re.sub(r"\s+", " ", text)
    hit = MONEY_RE.search(flat) or NEW_MONEY_RE.search(flat)
    if not hit:
        return None, None
    return hit.group(1), hit.group(2).replace(",", ".")


def push_stowa(buyer: str, product: str, currency: str, amount: str, letter: str, sent: float) -> str:
    """Отдаёт продажу серверу Stowa. Ответ — paid, renewed, repeated, wait
    (письмо с общим названием, lava ещё не показала подписку — оставить до
    следующего прохода), early или foreign."""
    body = {"email": buyer, "title": product, "currency": currency,
            "amount": amount, "letter": letter,
            "sent_at": datetime.fromtimestamp(sent, timezone.utc).isoformat()}
    req = urllib.request.Request(
        STOWA_HOOK, data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json",
                 "Authorization": "Basic " + stowa_basic()})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.loads(r.read().decode()).get("result", "")


# ── разбор письма ────────────────────────────────────────────────────────

def parse_sale(text: str) -> tuple[str | None, str | None]:
    """Из письма достаём почту покупателя и название товара.

    Строка выглядит так: «почта@пример.ru купил ваш продукт Togetherly+ —
    полный доступ». Берём первую почту перед словом «купил», иначе можно
    зацепить адрес поддержки lava из подвала письма.

    С 12.12.2026 lava шлёт письмо другого вида: «Продукт: Togetherly+ —
    полный доступ Тариф: … Покупатель: почта@пример.ru Стоимость: RUB 900».
    Прежний разбор его не узнавал, и двое оплативших сутки сидели без Плюса
    (письмо Эмилии 14.12.2026). Сначала пробуем новый вид, потом старый.
    """
    flat = re.sub(r"\s+", " ", text)
    new = NEW_SALE_RE.search(flat)
    if new:
        return new.group("buyer"), new.group("product").strip(" .—-") or None
    head = text.split("купил", 1)
    if len(head) < 2:
        return None, None
    emails = EMAIL_RE.findall(head[0])
    buyer = emails[-1] if emails else None
    tail = head[1]
    product = tail.split("На ваш баланс", 1)[0]
    product = re.sub(r"\s+", " ", product).replace("ваш продукт", "").strip(" .—-")
    return buyer, product or None


def is_plus(product: str | None) -> bool:
    low = (product or "").lower()
    return any(p in low for p in PLUS_PRODUCTS)


def product_sku(product: str | None) -> str | None:
    """uuid товара для роута по названию из письма. None — товар незнакомый.

    Элементы каталога проверяются первыми: в их названиях тоже есть слово
    Togetherly («…стикера настроений для Togetherly»)."""
    low = (product or "").lower()
    for name, sku in CATALOG_PRODUCTS.items():
        if name in low:
            return sku
    if is_plus(product):
        return PLUS_SKU
    return None




# ── проход ───────────────────────────────────────────────────────────────

def run_folder(box: imaplib.IMAP4_SSL, folder: str) -> tuple:
    """Разобрать письма lava в одной папке: (разобрано, пропущено, писем lava)."""
    # Имя с пробелом («Junk Mail») сервер понимает только в кавычках.
    typ, _ = box.select(chr(34) + folder + chr(34))
    if typ != "OK":
        return 0, 0, 0
    ids = recent_ids(box)
    done_count = skipped = seen = 0
    for mid in ids:
        typ, data = box.fetch(mid, "(RFC822)")
        if typ != "OK" or not data or not isinstance(data[0], tuple):
            continue
        msg = email.message_from_bytes(data[0][1])
        text = message_text(msg)
        if "lava" not in sender_of(msg) and "lava" not in text.lower():
            continue
        seen += 1
        if "успешная продажа" not in text.lower():
            continue
        buyer, product = parse_sale(text)
        if not buyer:
            log(f"письмо {mid.decode()}: почту покупателя разобрать не вышло")
            continue
        if is_fern(product):
            try:
                answer = push_fern(fern_payload(buyer, product))
            except Exception as err:                # noqa: BLE001
                log(f"{buyer}: бот не ответил ({describe(err)}) — письмо оставляю")
                continue
            if answer != "ok":
                log(f"{buyer}: бот не взял продажу «{product}» ({answer}) — "
                    f"письмо в папку {BOX_HAND}")
                skipped += 1
                move(box, mid, BOX_HAND)
                continue
            where = " (из спама)" if folder == BOX_JUNK else ""
            log(f"{buyer}: продажа Fern отдана боту, ключ ждёт в @SnTAppsBot "
                f"(товар «{product}»){where}")
            move(box, mid, BOX_DONE)
            done_count += 1
            continue

        if is_stowa(product):
            currency, amount = parse_money(text)
            where = " (из спама)" if folder == BOX_JUNK else ""
            if not lava_signed(msg):
                log(f"{buyer}: письмо о продаже Stowa без подписи lava — "
                    f"не выдаю, письмо в папку {BOX_HAND}")
                skipped += 1
                move(box, mid, BOX_HAND)
                continue
            # Повтор письма о той же продаже (lava рассылает его пачкой) —
            # только запомнить и убрать, как у Плюса: позже двух суток сервер
            # Stowa принял бы повтор за продление.
            fp, ts = fingerprint(text), mail_ts(msg)
            seen_map = load_seen()
            earlier = seen_map.get(fp, [])
            if is_resend(earlier, ts):
                seen_map[fp] = earlier + [ts]
                save_seen(seen_map)
                log(f"{buyer}: повтор письма lava о той же продаже Stowa — пропускаю{where}")
                move(box, mid, BOX_DONE)
                done_count += 1
                continue
            if not currency:
                log(f"{buyer}: сумму в письме Stowa разобрать не вышло — "
                    f"письмо в папку {BOX_HAND}")
                skipped += 1
                move(box, mid, BOX_HAND)
                continue
            # Номер письма — тело и время, как у Плюса: повтор того же письма
            # сервер Stowa узнает сам и второй раз не продлит.
            letter = f"{fp}:{int(ts)}"
            try:
                answer = push_stowa(buyer, product, currency, amount, letter, ts)
            except Exception as err:                # noqa: BLE001
                log(f"{buyer}: сервер Stowa не ответил ({describe(err)}) — письмо оставляю")
                continue
            if answer == "wait":
                log(f"{buyer}: «{product}» — lava ещё не показала подписку, "
                    f"письмо оставляю до следующего прохода{where}")
                continue
            if answer not in ("paid", "renewed", "repeated"):
                why = {"foreign": "у этой почты нет подписки Stowa (Wallet+?)",
                       "early": "продление задолго до срока, проверить руками"}.get(answer, answer)
                log(f"{buyer}: сервер Stowa не взял продажу «{product}» ({why}) — "
                    f"письмо в папку {BOX_HAND}")
                skipped += 1
                move(box, mid, BOX_HAND)
                continue
            note = {"paid": "подписка Stowa открыта на почту покупки",
                    "renewed": "подписка Stowa продлена",
                    "repeated": "эта оплата Stowa уже засчитана"}[answer]
            log(f"{buyer}: {note} (товар «{product}», {currency} {amount}){where}")
            seen_map[fp] = earlier + [ts]
            save_seen(seen_map)
            move(box, mid, BOX_DONE)
            done_count += 1
            continue

        sku = product_sku(product)
        if not sku:
            # Товар, которого нет ни в Плюсе, ни в CATALOG_PRODUCTS: роут
            # опознаёт товар по uuid, а в письме одно название. Такое письмо
            # уезжает в папку «руками» и остаётся на виду — молча терять
            # оплату нельзя.
            log(f"{buyer}: товар «{product}» скрипту незнаком — "
                f"письмо в папку {BOX_HAND}, разобрать руками")
            skipped += 1
            move(box, mid, BOX_HAND)
            continue

        # Повтор письма о той же продаже — только запомнить и убрать.
        fp, ts = fingerprint(text), mail_ts(msg)
        seen_map = load_seen()
        earlier = seen_map.get(fp, [])
        if is_resend(earlier, ts):
            seen_map[fp] = earlier + [ts]
            save_seen(seen_map)
            where = " (из спама)" if folder == BOX_JUNK else ""
            log(f"{buyer}: повтор письма lava о той же продаже — пропускаю (товар «{product}»){where}")
            move(box, mid, BOX_DONE)
            done_count += 1
            continue

        try:
            # Номер заказа — тело письма и его время: у двух настоящих
            # покупок с одной почты тела одинаковые, время разное.
            answer = push_sale(sale_payload(buyer, product, order=f"{fp}:{int(ts)}", sku=sku))
        except Exception as err:                    # noqa: BLE001
            # Роут недоступен или ответил ошибкой: письмо остаётся на месте,
            # следующий проход попробует снова.
            log(f"{buyer}: роут не ответил ({describe(err)}) — письмо оставляю")
            continue

        note, accepted = verdict(answer)
        where = " (из спама)" if folder == BOX_JUNK else ""
        log(f"{buyer}: {note} (товар «{product}»){where}")
        if not accepted:
            continue
        seen_map[fp] = earlier + [ts]
        save_seen(seen_map)
        move(box, mid, BOX_DONE)
        done_count += 1
    return done_count, skipped, seen


def main() -> int:
    box = imap_connect()
    done = skipped = seen = 0
    for folder in ("INBOX", BOX_JUNK):
        d, sk, n = run_folder(box, folder)
        done, skipped, seen = done + d, skipped + sk, seen + n

    if not seen:
        log("новых писем нет")
    else:
        log(f"проход закончен: разобрано {done}, пропущено {skipped}, "
            f"писем от lava {seen}")
    box.logout()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:                        # noqa: BLE001
        log(f"сбой прохода: {describe(exc)}")
        sys.exit(1)

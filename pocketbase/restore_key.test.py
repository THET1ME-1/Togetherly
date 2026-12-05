# -*- coding: utf-8 -*-
"""Живой тест ключей восстановления входа на проде (тестовая учётка А).

Запуск с ноутбука: PYTHONPATH=<папка с webauthn и cbor2> python3 pocketbase/restore_key.test.py
Флаг --off: проверить, что при /opt/hotpath/restore.off все ручки отвечают 404.

Телефон тест изображает сам (ключ ES256, тот же сборщик ответов, что в
hotpath/test_restore_keys.py), origin берёт из assetlinks.json — ровно те строки,
что ждёт сервер в RESTORE_ORIGINS.
"""
import base64
import json
import os
import sys
import urllib.error
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "hotpath"))
import restore_keys as rk  # noqa: E402
from test_restore_keys import Phone  # noqa: E402

BASE = os.environ.get("BASE", "https://togetherly.day")
PAIR = os.path.expanduser("~/keys/togetherly-test-pair.txt")


def account_a():
    for line in open(PAIR, encoding="utf-8"):
        if line.startswith("A:"):
            parts = line.split()
            return parts[1], parts[3]
    raise SystemExit("нет учётки А")


def call(path, body=None, token=None):
    req = urllib.request.Request(BASE + path, data=json.dumps(body or {}).encode(), method="POST",
                                 headers={"Content-Type": "application/json", "User-Agent": "togetherly-restore-test"})
    if token:
        req.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def play_origin():
    with urllib.request.urlopen(BASE + "/.well-known/assetlinks.json", timeout=20) as r:
        links = json.loads(r.read())
    fingerprint = links[0]["target"]["sha256_cert_fingerprints"][0]
    raw = bytes.fromhex(fingerprint.replace(":", ""))
    return "android:apk-key-hash:" + base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def check(ok, what):
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        sys.exit(1)


def main():
    if "--off" in sys.argv:
        for path in ("/api/restore-key/login-options", "/api/restore-key/login"):
            status, _ = call(path)
            check(status == 404, f"{path} при restore.off → 404")
        return

    email, password = account_a()
    status, auth = call("/api/collections/users/auth-with-password", {"identity": email, "password": password})
    check(status == 200, "вход учёткой А паролем")
    token, uid = auth["token"], auth["record"]["id"]

    phone = Phone(origin=play_origin())
    status, options = call("/api/restore-key/register-options", {}, token)
    check(status == 200 and options.get("rp", {}).get("id") == "togetherly.day", "параметры создания ключа")
    status, out = call("/api/restore-key/register-options", {})
    check(status in (401, 403), "параметры создания без входа — отказ")

    status, out = call("/api/restore-key/register", {"response": phone.create(options)}, token)
    check(status == 200 and out.get("credId"), "ключ сохранён")
    cred_id = out["credId"]
    status, st = call("/api/restore-key/status", {"credId": cred_id}, token)
    check(status == 200 and st.get("alive") is True, "ключ жив")

    status, options = call("/api/restore-key/login-options")
    check(status == 200 and options.get("rpId") == "togetherly.day", "параметры входа без входа")
    status, out = call("/api/restore-key/login", {"response": phone.assert_(options, rk.user_handle(uid))})
    check(status == 200 and out.get("record", {}).get("id") == uid and out.get("token"), "вход ключом даёт токен А")
    status, me = call("/api/collections/users/auth-refresh", {}, out["token"])
    check(status == 200 and me["record"]["id"] == uid, "токен из ключа рабочий")

    status, _ = call("/api/restore-key/login", {"response": phone.assert_(options, rk.user_handle(uid))})
    check(status == 401, "тот же проверочный код второй раз — отказ")

    # Смена пароля гасит ключи; пароль возвращаем обратно.
    new_password = password + "-x"
    req = urllib.request.Request(BASE + f"/api/collections/users/records/{uid}", method="PATCH",
                                 data=json.dumps({"oldPassword": password, "password": new_password,
                                                  "passwordConfirm": new_password}).encode(),
                                 headers={"Content-Type": "application/json", "Authorization": token,
                                          "User-Agent": "togetherly-restore-test"})
    with urllib.request.urlopen(req, timeout=30) as r:
        check(r.status == 200, "пароль сменён")
    try:
        status, options = call("/api/restore-key/login-options")
        status, _ = call("/api/restore-key/login", {"response": phone.assert_(options, rk.user_handle(uid))})
        check(status == 401, "после смены пароля вход ключом — отказ")
        _, auth3 = call("/api/collections/users/auth-with-password", {"identity": email, "password": new_password})
        status, st = call("/api/restore-key/status", {"credId": cred_id}, auth3["token"])
        check(status == 200 and st.get("alive") is False, "после смены пароля ключ не жив")
    finally:
        status, auth2 = call("/api/collections/users/auth-with-password", {"identity": email, "password": new_password})
        req = urllib.request.Request(BASE + f"/api/collections/users/records/{uid}", method="PATCH",
                                     data=json.dumps({"oldPassword": new_password, "password": password,
                                                      "passwordConfirm": password}).encode(),
                                     headers={"Content-Type": "application/json", "Authorization": auth2["token"],
                                              "User-Agent": "togetherly-restore-test"})
        with urllib.request.urlopen(req, timeout=30) as r:
            check(r.status == 200, "пароль возвращён")

    # Отзыв своего ключа (как при выходе из аккаунта).
    status, auth = call("/api/collections/users/auth-with-password", {"identity": email, "password": password})
    token = auth["token"]
    phone2 = Phone(origin=play_origin())
    _, options = call("/api/restore-key/register-options", {}, token)
    _, out = call("/api/restore-key/register", {"response": phone2.create(options)}, token)
    status, out2 = call("/api/restore-key/revoke", {"credId": out["credId"]}, token)
    check(status == 200 and out2.get("revoked") == 1, "свой ключ отозван")
    _, options = call("/api/restore-key/login-options")
    status, _ = call("/api/restore-key/login", {"response": phone2.assert_(options, rk.user_handle(uid))})
    check(status == 401, "отозванным ключом не войти")

    codes = [call("/api/restore-key/login-options")[0] for _ in range(32)]
    check(429 in codes, "частые запросы параметров входа — 429")
    print("всё прошло", cred_id)


if __name__ == "__main__":
    main()

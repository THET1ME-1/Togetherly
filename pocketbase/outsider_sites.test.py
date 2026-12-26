"""Чужой и сайт игр, письма, оплата lava, удаление аккаунта, панели.

Продолжение outsider_access.test.py: то, где живые письма и счета. Письмо
уходит одно, на проверочный ящик Resend; счета не заводятся — проверяем отказы.
Перед запуском на сервере `touch /run/probe_watch_quiet`.

    python3 pocketbase/outsider_sites.test.py
"""
import sys
import urllib.parse
from pathlib import Path

src = (Path(__file__).parent / "record_guard.test.py").read_text().split("\nme, ")[0]
exec(compile(src, "record_guard.test.py", "exec"))
GAMES = "https://games.togetherly.day"
MARK = "zq" + rnd(12)


def at(base, *a, **k):
    global BASE
    was, BASE = BASE, base
    try:
        return api(*a, **k)
    finally:
        BASE = was


def no(name, res, codes=(400, 401, 403, 404, 405, 409, 410)):
    st, r = res
    check(f"{name} → {st}", st in codes and MARK not in json.dumps(r, ensure_ascii=False), r)


a, b, c = signup("sa"), signup("sb"), signup("sc")
people, G = [a, b, c], None
try:
    G = pair(a, b)
    C, A = c["token"], a["token"]

    print("1. сайт игр")
    st, h = at(GAMES, "/api/house", {"doc": {"name": MARK, "rooms": [], "items": []}}, A)
    hid = (h.get("house") or h).get("id")
    check("дом заведён", st == 200 and hid, (st, h))
    q = urllib.parse.quote(str(hid))
    for who, t in (("чужой", C), ("гость", None)):
        no(f"{who} читает дом", at(GAMES, f"/api/house?id={q}", None, t))
        no(f"{who} правит дом", at(GAMES, "/api/house/op", {"id": hid, "ops": [{"op": "name", "name": "взлом"}]}, t))
        no(f"{who} входит в дом", at(GAMES, "/api/house/here", {"id": hid, "cid": "probe1"}, t))
        no(f"{who} берёт пропуск дома", at(GAMES, "/api/house/ws", {"id": hid}, t))
        no(f"{who} удаляет дом", at(GAMES, f"/api/house?id={q}", None, t, method="DELETE"))
    st, r = at(GAMES, "/api/houses", None, C)
    check("в списке чужого дома нет", st == 200 and not r.get("houses"), r)
    st, r = at(GAMES, "/api/houses", None, b["token"])
    check("партнёр дом видит (проверка не пустая)", MARK in json.dumps(r), r)
    st, r = at(GAMES, "/api/history", {"game": "alias", "title": MARK}, A)
    st, r = at(GAMES, "/api/history", None, A)
    rows_ = r.get("items") or r.get("history") or []
    check("история партий пишется", MARK in json.dumps(r), (st, r))
    if rows_:
        at(GAMES, f"/api/history?id={rows_[0]['id']}", None, C, method="DELETE")
        check("чужой историю не стёр", MARK in json.dumps(at(GAMES, "/api/history", None, A)[1]))
    check("чужой истории не видит", MARK not in json.dumps(at(GAMES, "/api/history", None, C)[1]))
    no("гость читает историю", at(GAMES, "/api/history"))
    st, room = at(GAMES, "/api/room", {"game": "alias", "name": MARK, "deal": ["1", "2"]}, A)
    code = room.get("code")
    check("комната заведена", bool(code), room)
    for t in ("", "x" * 32):
        no("комната без своего пропуска: состояние", at(GAMES, f"/api/room?code={code}&token={t}"))
        for u, d in (("move", {"round": 1, "data": 1}), ("open", {"round": 1, "kind": "x", "data": 1}), ("end", {}), ("ws", {}), ("secrets", {"secrets": {"a": 1}})):
            no(f"комната без своего пропуска: {u}", at(GAMES, f"/api/room/{u}", {"code": code, "token": t, **d}))
    st, r = at(GAMES, "/api/room/mine", None, C)
    check("чужая комната не предлагается", code not in json.dumps(r), r)
    at(GAMES, "/api/room/end", {"code": code, "token": room.get("token")})

    print("2. панели и служебные входы")
    for base, u in ((GAMES, "/rt/admin/auth"), (GAMES, "/rt/api"), (GAMES, "/rt/api/info"), (GAMES, "/rt/metrics"), (GAMES, "/rt/debug/pprof/"),
                    (GAMES, "/votes.db"), (GAMES, "/tree/data/../votes.db"), (GAMES, "/.git/config"),
                    (BASE, "/connection/../admin/auth"), (BASE, "/api/tessera/"), (BASE, "/api/tessera/api/state"), (BASE, "/api/tessera/api/login"),
                    ("https://admin.togetherly.day", "/tessera/api/core"), ("https://admin.togetherly.day", "/tessera/api/file?path=/etc/passwd"),
                    ("https://admin.togetherly.day", "/adminauth/modsecret"), ("https://plans.togetherly.day", "/api/collections/users/records")):
        st, r = at(base, u)
        page = r.get("bytes", 0) and u in ("/connection/../admin/auth",)
        check(f"{base[8:]}{u} → {st}", st in (400, 401, 403, 404, 405) or st == 302 or (base.startswith("https://plans") and "items" not in r) or page, r)

    print("3. письма и вход")
    no("код почты без входа", api("/api/account/email-change/request", {"email": "delivered@resend.dev"}))
    no("занять чужую почту", api("/api/account/email-change/request", {"email": api("/api/auth/methods", None, A)[1]["email"]}, C))
    st, r = api("/api/account/email-change/request", {"email": "delivered@resend.dev"}, C)
    if st == 409:
        print("  ---  проверочный ящик занят прошлым прогоном", r)
    else:
        check(f"код на новую почту уходит → {st}", st == 200, r)
        no("второй код сразу", api("/api/account/email-change/request", {"email": "delivered@resend.dev"}, C), (429,))
        no("чужой код к моей заявке", api("/api/account/email-change/confirm", {"email": "delivered@resend.dev", "code": "000000"}, A))
        last = [api("/api/account/email-change/confirm", {"email": "delivered@resend.dev", "code": f"{i:06d}"}, C) for i in range(7)][-1]
        no("подбор кода обрывается", last, (429,))
    no("пароль без старого", api("/api/auth/set-password", {"password": "Vzlom12345!"}, C), (409,))
    no("пароль без входа", api("/api/auth/set-password", {"password": "Vzlom12345!"}))
    no("смена пароля без старого", api(f"/api/collections/users/records/{c['uid']}", {"password": "Vzlom12345!", "passwordConfirm": "Vzlom12345!"}, C, method="PATCH"))
    no("смена почты правкой записи", (lambda r: (400 if r[0] != 200 or api("/api/auth/methods", None, C)[1]["email"] != "vzlom@example.com" else 200, r[1]))(
        api(f"/api/collections/users/records/{c['uid']}", {"email": "vzlom@example.com"}, C, method="PATCH")))
    for u, d in (("confirm-password-reset", {"token": "e30.e30.x", "password": "Vzlom12345!", "passwordConfirm": "Vzlom12345!"}), ("confirm-verification", {"token": "e30.e30.x"}),
                 ("confirm-email-change", {"token": "e30.e30.x", "password": "x"}), ("request-otp", {"email": "a@example.com"}), ("auth-with-otp", {"otpId": "x", "password": "1"}),
                 (f"impersonate/{a['uid']}", {"duration": 60})):
        no(f"users/{u}", api(f"/api/collections/users/{u}", d, C))
    no("код через партнёра: выдуманный", api("/api/auth/partner-reset/verify", {"email": "nobody@example.com", "code": "000000"}))
    no("код через партнёра: выдуманный пропуск", api("/api/auth/partner-reset/complete", {"ticket": "x" * 40, "password": "Vzlom12345!"}))
    no("обращение без входа", api("/api/feedback", {"kind": "bug", "text": "x"}))

    print("4. оплата")
    paid = {"eventType": "payment.success", "status": "completed", "buyer": {"email": api("/api/auth/methods", None, C)[1]["email"]}, "product": {"id": "ec861b44-a4b7-49e3-aa0e-e4608abdb0f0"}, "contractId": rnd(20)}
    for u in ("/api/lava/webhook", "/api/lava/webhook?key=", "/api/lava/webhook?key=undefined", "/api/fern/lava", "/api/money/lava"):
        no(f"выдуманная оплата {u}", api(u, paid), (401, 403))
    no("подарок в чужую пару: счёт", api("/api/lava/checkout", {"gift": True, "groupId": G}, C), (400, 403))
    st, r = api(f"/api/lava/gift?groupId={G}", None, C)
    check("цена подарка чужому — без людей из пары", not r.get("partners") and a["uid"] not in json.dumps(r), r)
    no("счёт без входа", api("/api/lava/checkout", {}))
    no("код Плюса наугад", api("/api/coins/redeem", {"code": "TG-AAAA-AAAA"}, C))
    no("код Плюса наугад со страницы", api("/api/plus/activate", {"code": "TG-AAAA-AAAA", "email": paid["buyer"]["email"]}))
    no("выдуманный возврат Apple", api("/api/apple/notifications", {"signedPayload": "a.b.c"}))
    no("подарки ёлки без ключа", api("/api/giant/grant", {"grant_id": "x", "group": G, "tier": 1}))
    me = api(f"/api/collections/users/records/{c['uid']}", None, C)[1]
    check("Плюса и монет не появилось", not me.get("plus") and not me.get("coins"), me.get("coins"))

    print("5. удаление аккаунта")
    st, r = api("/api/collections/chat_messages/records", {"id": rnd(15), "group_id": G, "user_uid": b["uid"], "text": MARK, "ts": 1798300000000, "user_name": "X"}, b["token"])
    for u in ("/api/account/schedule-delete", "/api/account/cancel-delete"):
        no(f"без входа {u}", api(u, {"uid": a["uid"]}))
    no("чужой удаляет аккаунт", api(f"/api/collections/users/records/{a['uid']}", None, C, method="DELETE"))
    no("партнёр удаляет аккаунт", api(f"/api/collections/users/records/{a['uid']}", None, b["token"], method="DELETE"))
    st, _ = api("/api/account/schedule-delete", {"uid": a["uid"]}, C)
    check("чужая заявка на удаление ложится на себя", not api(f"/api/collections/users/records/{a['uid']}", None, A)[1].get("delete_after"), st)
    st, _ = api(f"/api/collections/users/records/{a['uid']}", None, A, method="DELETE")
    check(f"свой аккаунт удаляется → {st}", st == 204)
    no("старый вход после удаления", api("/api/collections/users/auth-refresh", {}, A))
    check("старый вход после удаления чата не видит", MARK not in json.dumps(api(f"/api/collections/chat_messages/records?filter=" + urllib.parse.quote(f"group_id='{G}'"), None, A)[1]))
    check("сообщение партнёра цело", MARK in json.dumps(rows("chat_messages", f"group_id='{G}'", b)))
finally:
    if G:
        api(f"/api/collections/groups/records/{G}", None, b["token"], method="DELETE")
    print("уборка:", [api(f"/api/collections/users/records/{w['uid']}", None, w["token"], method="DELETE")[0] for w in people])
print(f"\nпрошло {passed}, мимо {failed}")
sys.exit(1 if failed else 0)

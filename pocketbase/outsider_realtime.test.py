"""Живые события PocketBase: чужой без пары подписан на всё и не слышит ничего.

    python3 pocketbase/outsider_realtime.test.py
"""
import json
import sys
import threading
import time
import urllib.request
from pathlib import Path

src = (Path(__file__).parent / "record_guard.test.py").read_text().split("\npeople = ")[0].split("\nme, ")[0]
exec(compile(src, "record_guard.test.py", "exec"))


def listen(who, got, ready):
    r = urllib.request.Request(BASE + "/api/realtime", headers={"Accept": "text/event-stream"})
    s = urllib.request.urlopen(r, timeout=25)
    ev = ""
    try:
        for line in s:
            t = line.decode().strip()
            if t.startswith("event:"):
                ev = t[6:].strip()
            elif t.startswith("data:"):
                d = json.loads(t[5:])
                if ev == "PB_CONNECT":
                    st, _ = api("/api/realtime", {"clientId": d["clientId"], "subscriptions": [f"{c}/*" for c in (
                        "media", "users", "user_presence", "groups", "memories", "gifts", "chest_opens", "club_entries")]}, who["token"])
                    ready.append(st)
                else:
                    got.append((ev, d.get("record", {}).get("uid") or d.get("record", {}).get("user_uid") or d.get("record", {}).get("id")))
    except Exception:
        pass


out, owner = signup("rt-out"), signup("rt-own")
try:
    a, b, ra, rb = [], [], [], []
    for who, g, r in ((out, a, ra), (owner, b, rb)):
        threading.Thread(target=listen, args=(who, g, r), daemon=True).start()
    time.sleep(5)
    st, av = upload_avatar(owner)
    api(f"/api/collections/users/records/{owner['uid']}", {"display_name": "Probe RT"}, owner["token"], method="PATCH")
    time.sleep(7)
    api(f"/api/collections/media/records/{av.get('id')}", None, owner["token"], method="DELETE")
    time.sleep(3)
    check("подписки приняты", ra == rb == [204] or ra == rb == [200], (ra, rb))
    check("хозяин свои события слышит (проверка не пустая)", len(b) >= 2, b)
    check("чужой не слышит ничего", not a, a[:5])
finally:
    print("уборка:", [api(f"/api/collections/users/records/{w['uid']}", None, w["token"], method="DELETE")[0] for w in (out, owner)])
sys.exit(1 if failed else 0)

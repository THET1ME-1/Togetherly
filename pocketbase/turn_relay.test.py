#!/usr/bin/env python3
"""Ретранслятор звонков жив: два клиента через него передают данные друг другу.

Берёт адрес и ключи там же, где приложение (`/api/watch/rtc`, тестовая пара).
22.12.2026: после переезда на прокси `rt.togetherly.day` смотрел туда, где
coturn не было, и сутки звонки молчали («не слышим друг друга»).

Запуск с ноутбука: python3 pocketbase/turn_relay.test.py
"""
import hashlib
import hmac
import importlib.util
import os
import re
import socket
import struct
import sys

spec = importlib.util.spec_from_file_location(
    "live", os.path.join(os.path.dirname(os.path.abspath(__file__)), "chat_attachments.test.py"))
live = importlib.util.module_from_spec(spec)
spec.loader.exec_module(live)
MAGIC = 0x2112A442


class Client:
    """Кусочек протокола TURN (RFC 5766): выделить порт, разрешить, передать."""

    def __init__(self, host, user, password, tcp):
        self.user, self.password, self.realm, self.nonce, self.tcp = user, password, None, None, tcp
        self.s = socket.create_connection((host, 3478), 8) if tcp else socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        if not tcp:
            self.s.connect((host, 3478))
        self.s.settimeout(6)

    def read(self):
        if not self.tcp:
            return self.s.recv(2048)
        head = self.exact(20)
        return head + self.exact(struct.unpack("!H", head[2:4])[0])

    def exact(self, n):
        out = b""
        while len(out) < n:
            part = self.s.recv(n - len(out))
            if not part:
                raise OSError("обрыв")
            out += part
        return out

    def ask(self, kind, attrs):
        tid = os.urandom(12)
        body = b"".join(self.attr(t, v) for t, v in attrs)
        if self.nonce:
            body += self.attr(0x0006, self.user.encode()) + self.attr(0x0014, self.realm) + self.attr(0x0015, self.nonce)
            key = hashlib.md5(f"{self.user}:{self.realm.decode()}:{self.password}".encode()).digest()
            head = struct.pack("!HHI", kind, len(body) + 24, MAGIC) + tid
            body += self.attr(0x0008, hmac.new(key, head + body, hashlib.sha1).digest())
        self.s.sendall(struct.pack("!HHI", kind, len(body), MAGIC) + tid + body)
        return self.parse(self.read())

    @staticmethod
    def attr(t, v):
        return struct.pack("!HH", t, len(v)) + v + b"\0" * (-len(v) % 4)

    @staticmethod
    def parse(d):
        kind, n = struct.unpack("!HH", d[:4])
        out, i = {}, 20
        while i < 20 + n:
            t, m = struct.unpack("!HH", d[i:i + 4])
            out[t] = d[i + 4:i + 4 + m]
            i += 4 + m + (-m % 4)
        return kind, out

    def allocate(self):
        want = [(0x0019, b"\x11\0\0\0")]
        kind, a = self.ask(0x0003, want)
        if kind == 0x0113 and 0x0015 in a:
            self.realm, self.nonce = a[0x0014], a[0x0015]
            kind, a = self.ask(0x0003, want)
        return a.get(0x0016) if kind == 0x0103 else None


def main():
    text = open(live.KEYS, encoding="utf-8").read()
    password = re.search(r"/ (\S+)\s+id", text).group(1)
    token, _ = live.login("claude-test-231a@togetherly.day", password)
    _, res = live.api("/api/watch/rtc", token=token)
    turn = next(x for x in res["iceServers"] if "username" in x)
    host = re.match(r"turn:([^:]+)", turn["urls"][0]).group(1)
    for tcp in (False, True):
        name = "TCP" if tcp else "UDP"
        try:
            a, b = (Client(host, turn["username"], turn["credential"], tcp) for _ in range(2))
            pa, pb = a.allocate(), b.allocate()
            live.check(f"{name}: оба получили место на ретрансляторе", bool(pa and pb))
            ka, _ = a.ask(0x0008, [(0x0012, pb)])
            kb, _ = b.ask(0x0008, [(0x0012, pa)])
            live.check(f"{name}: разрешение друг для друга", ka == kb == 0x0108, f"{ka:#x} {kb:#x}")
            note = b"slyshno"
            body = Client.attr(0x0012, pb) + Client.attr(0x0013, note)
            a.s.sendall(struct.pack("!HHI", 0x0016, len(body), MAGIC) + os.urandom(12) + body)
            _, got = Client.parse(b.read())
            live.check(f"{name}: данные дошли до второго", got.get(0x0013) == note, str(got))
        except Exception as e:
            live.check(f"{name}: ретранслятор отвечает", False, repr(e))
    print("итог:", len(live.OK), "верно,", len(live.FAIL), "провалов")
    sys.exit(bool(live.FAIL))


if __name__ == "__main__":
    main()

# -*- coding: utf-8 -*-
"""Ключи восстановления входа (Restore Credentials) — python3 pocketbase/hotpath/test_restore_keys.py

Ответы телефона тест собирает сам, как их отдаёт Credential Manager: ключ ES256,
`origin` вида `android:apk-key-hash:…`, attestation `none`. Хранилище — в памяти
(`MemoryStore`), то же поведение, что у Postgres, проверяет живой тест на сервере.
"""
import asyncio
import base64
import hashlib
import json
import os
import struct
import sys
import unittest

import cbor2
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec

sys.path.insert(0, os.path.dirname(__file__))
import restore_keys as rk  # noqa: E402

ORIGIN = "android:apk-key-hash:" + rk.b64url(hashlib.sha256(b"play-signing-cert").digest())
OTHER_ORIGIN = "android:apk-key-hash:" + rk.b64url(hashlib.sha256(b"someone-else").digest())
UID = "omtqb9zl5z59lu0"


def b64(raw: bytes) -> str:
    return rk.b64url(raw)


def unb64(s: str) -> bytes:
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


class Phone:
    """Телефон с одним ключом восстановления."""

    def __init__(self, origin=ORIGIN, rp_id=rk.RP_ID):
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.cred_id = os.urandom(16)
        self.origin = origin
        self.rp_hash = hashlib.sha256(rp_id.encode()).digest()
        self.count = 0

    def _client_data(self, kind: str, challenge: str) -> bytes:
        return json.dumps({"type": kind, "challenge": challenge, "origin": self.origin}).encode()

    def create(self, options: dict) -> str:
        numbers = self.key.public_key().public_numbers()
        cose = cbor2.dumps({1: 2, 3: -7, -1: 1, -2: numbers.x.to_bytes(32, "big"), -3: numbers.y.to_bytes(32, "big")})
        attested = b"\x00" * 16 + struct.pack(">H", len(self.cred_id)) + self.cred_id + cose
        auth_data = self.rp_hash + bytes([0x01 | 0x04 | 0x40]) + struct.pack(">I", 0) + attested
        attestation = cbor2.dumps({"fmt": "none", "attStmt": {}, "authData": auth_data})
        return json.dumps({
            "id": b64(self.cred_id), "rawId": b64(self.cred_id), "type": "public-key",
            "response": {
                "clientDataJSON": b64(self._client_data("webauthn.create", options["challenge"])),
                "attestationObject": b64(attestation),
            },
        })

    def assert_(self, options: dict, user_handle: str, flags=0x01, bad_signature=False) -> str:
        auth_data = self.rp_hash + bytes([flags]) + struct.pack(">I", self.count)
        client = self._client_data("webauthn.get", options["challenge"])
        signed = auth_data + hashlib.sha256(client).digest()
        signature = self.key.sign(signed, ec.ECDSA(hashes.SHA256()))
        if bad_signature:
            signature = ec.generate_private_key(ec.SECP256R1()).sign(signed, ec.ECDSA(hashes.SHA256()))
        return json.dumps({
            "id": b64(self.cred_id), "rawId": b64(self.cred_id), "type": "public-key",
            "response": {
                "clientDataJSON": b64(client),
                "authenticatorData": b64(auth_data),
                "signature": b64(signature),
                "userHandle": user_handle,
            },
        })


class Часы:
    def __init__(self):
        self.t = 1_800_000_000.0

    def __call__(self):
        return self.t


def run(coro):
    return asyncio.run(coro)


class Восстановление(unittest.TestCase):
    def setUp(self):
        self.clock = Часы()
        self.keys = rk.RestoreKeys(rk.MemoryStore(), [ORIGIN], clock=self.clock)

    def register(self, phone: Phone, uid=UID) -> str:
        options = run(self.keys.registration_options(uid, "a@example.com", "Аня"))
        return run(self.keys.finish_registration(uid, phone.create(options)))

    def login(self, phone: Phone, uid=UID, **kw) -> str:
        options = run(self.keys.login_options())
        return run(self.keys.finish_login(phone.assert_(options, rk.user_handle(uid), **kw)))

    def test_register_then_login_returns_uid(self):
        phone = Phone()
        cred = self.register(phone)
        self.assertEqual(cred, b64(phone.cred_id))
        self.assertEqual(self.login(phone), UID)

    def test_registration_options_shape(self):
        options = run(self.keys.registration_options(UID, "a@example.com", "Аня"))
        self.assertEqual(options["rp"], {"id": "togetherly.day", "name": "Togetherly"})
        self.assertEqual(options["pubKeyCredParams"], [{"type": "public-key", "alg": -7}])
        self.assertEqual(options["attestation"], "none")
        self.assertEqual(options["authenticatorSelection"],
                         {"requireResidentKey": True, "residentKey": "required", "userVerification": "required"})
        self.assertEqual(options["user"]["name"], "a@example.com")
        self.assertEqual(options["user"]["displayName"], "Аня")

    def test_login_options_shape(self):
        options = run(self.keys.login_options())
        self.assertEqual(options["rpId"], "togetherly.day")
        self.assertEqual(options["allowCredentials"], [])
        self.assertEqual(options["userVerification"], "preferred")

    def test_user_id_is_base64url_without_padding(self):
        options = run(self.keys.registration_options(UID, "a@example.com", "Аня"))
        for value in (options["user"]["id"], options["challenge"]):
            self.assertNotIn("=", value)
            self.assertNotIn("+", value)
            self.assertNotIn("/", value)
        self.assertEqual(unb64(options["user"]["id"]), UID.encode())

    def test_uv_false_up_true_accepted(self):
        phone = Phone()
        self.register(phone)
        self.assertEqual(self.login(phone, flags=0x01), UID)

    def test_wrong_origin_rejected(self):
        good = Phone()
        self.register(good)
        stranger = Phone(origin=OTHER_ORIGIN)
        stranger.key, stranger.cred_id = good.key, good.cred_id
        with self.assertRaises(rk.RestoreError):
            self.login(stranger)

    def test_wrong_rp_hash_rejected(self):
        phone = Phone()
        self.register(phone)
        phone.rp_hash = hashlib.sha256(b"evil.example").digest()
        with self.assertRaises(rk.RestoreError):
            self.login(phone)

    def test_bad_signature_rejected(self):
        phone = Phone()
        self.register(phone)
        with self.assertRaises(rk.RestoreError):
            self.login(phone, bad_signature=True)

    def test_user_handle_must_match_key_owner(self):
        phone = Phone()
        self.register(phone)
        with self.assertRaises(rk.RestoreError):
            self.login(phone, uid="someoneelse0000")

    def test_challenge_single_use(self):
        phone = Phone()
        self.register(phone)
        options = run(self.keys.login_options())
        answer = phone.assert_(options, rk.user_handle(UID))
        self.assertEqual(run(self.keys.finish_login(answer)), UID)
        with self.assertRaises(rk.RestoreError):
            run(self.keys.finish_login(answer))

    def test_challenge_expired_rejected(self):
        phone = Phone()
        self.register(phone)
        options = run(self.keys.login_options())
        self.clock.t += rk.LOGIN_TTL + 1
        with self.assertRaises(rk.RestoreError):
            run(self.keys.finish_login(phone.assert_(options, rk.user_handle(UID))))

    def test_registration_challenge_belongs_to_its_user(self):
        phone = Phone()
        options = run(self.keys.registration_options(UID, "a@example.com", "Аня"))
        with self.assertRaises(rk.RestoreError):
            run(self.keys.finish_registration("someoneelse0000", phone.create(options)))

    def test_login_challenge_cannot_register(self):
        phone = Phone()
        options = run(self.keys.login_options())
        with self.assertRaises(rk.RestoreError):
            run(self.keys.finish_registration(UID, phone.create(options)))

    def test_revoked_key_rejected(self):
        phone = Phone()
        cred = self.register(phone)
        self.assertEqual(run(self.keys.revoke(UID, cred)), 1)
        with self.assertRaises(rk.RestoreError):
            self.login(phone)

    def test_revoke_all_keys_of_user(self):
        a, b = Phone(), Phone()
        self.register(a)
        self.register(b)
        self.assertEqual(run(self.keys.revoke(UID)), 2)
        for phone in (a, b):
            with self.assertRaises(rk.RestoreError):
                self.login(phone)

    def test_revoke_other_users_key_does_nothing(self):
        phone = Phone()
        cred = self.register(phone)
        self.assertEqual(run(self.keys.revoke("someoneelse0000", cred)), 0)
        self.assertEqual(self.login(phone), UID)

    def test_unknown_cred_rejected(self):
        self.register(Phone())
        with self.assertRaises(rk.RestoreError):
            self.login(Phone())

    def test_eleventh_key_revokes_oldest(self):
        phones = []
        for _ in range(rk.MAX_KEYS + 1):
            phone = Phone()
            self.register(phone)
            phones.append(phone)
            self.clock.t += 60
        with self.assertRaises(rk.RestoreError):
            self.login(phones[0])
        self.assertEqual(self.login(phones[-1]), UID)

    def test_idle_keys_revoked(self):
        phone = Phone()
        self.register(phone)
        self.clock.t += (rk.IDLE_DAYS + 1) * 86400
        self.assertEqual(run(self.keys.revoke_idle()), 1)
        with self.assertRaises(rk.RestoreError):
            self.login(phone)

    def test_alive_only_for_own_live_key(self):
        phone = Phone()
        cred = self.register(phone)
        self.assertTrue(run(self.keys.is_alive(UID, cred)))
        self.assertFalse(run(self.keys.is_alive("someoneelse0000", cred)))
        self.assertFalse(run(self.keys.is_alive(UID, "unknown")))
        run(self.keys.revoke(UID))
        self.assertFalse(run(self.keys.is_alive(UID, cred)))

    def test_origins_from_env(self):
        self.assertEqual(rk.origins_from_env(" a , b ,, "), ["a", "b"])
        self.assertEqual(rk.origins_from_env(""), [])


if __name__ == "__main__":
    unittest.main()

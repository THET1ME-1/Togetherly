# -*- coding: utf-8 -*-
"""Ключи восстановления входа (Restore Credentials, Android).

После входа телефон заводит ключ WebAuthn (ES256), закрытая часть живёт в сервисах
Google Play и переезжает на новый телефон с резервной копией. Сервер хранит открытый
ключ; на новом телефоне подпись этим ключом даёт обычный вход в аккаунт.

Документация: developer.android.com/identity/sign-in/restore-credentials-implementation.
Проверку подписи делает py_webauthn. Хранилище — Postgres (`PgStore`, таблицы в
`restore_keys.sql`); для тестов то же поведение у `MemoryStore`.
"""
import base64
import json
import secrets
import time
from dataclasses import dataclass, replace
from typing import Callable, List, Optional, Tuple

from webauthn import verify_authentication_response, verify_registration_response
from webauthn.helpers.exceptions import InvalidAuthenticationResponse, InvalidRegistrationResponse

RP_ID = "togetherly.day"
RP_NAME = "Togetherly"
REG_TTL = 300
LOGIN_TTL = 120
MAX_KEYS = 10
IDLE_DAYS = 400


def b64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def _unb64url(value: str) -> bytes:
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


def user_handle(uid: str) -> str:
    """`user.id` ключа: id аккаунта PocketBase (15 знаков ASCII), base64url без `=`."""
    return b64url(uid.encode())


def origins_from_env(value: str) -> List[str]:
    """`RESTORE_ORIGINS`: `android:apk-key-hash:…` через запятую."""
    return [x.strip() for x in (value or "").split(",") if x.strip()]


class RestoreError(Exception):
    """Отказ с причиной для журнала: challenge, verify, unknown, revoked, owner."""

    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = reason


@dataclass
class Key:
    cred_id: str
    uid: str
    public_key: bytes
    sign_count: int
    created: float
    last_used: float
    revoked_at: Optional[float] = None


class MemoryStore:
    """Хранилище в памяти — для тестов, поведение как у `PgStore`."""

    def __init__(self):
        self.challenges = {}
        self.keys = {}

    async def put_challenge(self, challenge: str, kind: str, uid: Optional[str], expires: float) -> None:
        self.challenges[challenge] = (kind, uid, expires)

    async def take_challenge(self, challenge: str) -> Optional[Tuple[str, Optional[str], float]]:
        return self.challenges.pop(challenge, None)

    async def add_key(self, key: Key) -> None:
        self.keys[key.cred_id] = key

    async def get_key(self, cred_id: str) -> Optional[Key]:
        return self.keys.get(cred_id)

    async def live_keys(self, uid: str) -> List[Key]:
        return [k for k in self.keys.values() if k.uid == uid and k.revoked_at is None]

    async def touch(self, cred_id: str, sign_count: int, now: float) -> None:
        self.keys[cred_id] = replace(self.keys[cred_id], sign_count=sign_count, last_used=now)

    async def revoke(self, uid: str, cred_id: Optional[str], now: float) -> int:
        done = 0
        for k in list(self.keys.values()):
            if k.uid == uid and k.revoked_at is None and (cred_id is None or k.cred_id == cred_id):
                self.keys[k.cred_id] = replace(k, revoked_at=now)
                done += 1
        return done

    async def revoke_idle(self, before: float, now: float) -> int:
        done = 0
        for k in list(self.keys.values()):
            if k.revoked_at is None and k.last_used < before:
                self.keys[k.cred_id] = replace(k, revoked_at=now)
                done += 1
        return done


class PgStore:
    """Хранилище в Postgres (таблицы `restore_keys`, `restore_challenges`)."""

    def __init__(self, pool):
        self.pool = pool

    async def put_challenge(self, challenge, kind, uid, expires):
        await self.pool.execute(
            "INSERT INTO restore_challenges (challenge, kind, uid, expires) VALUES ($1, $2, $3, to_timestamp($4))",
            challenge, kind, uid, expires)
        # Просроченные чистим по ходу: таблица живёт минутами.
        await self.pool.execute("DELETE FROM restore_challenges WHERE expires < now() - interval '1 hour'")

    async def take_challenge(self, challenge):
        row = await self.pool.fetchrow(
            "DELETE FROM restore_challenges WHERE challenge = $1 "
            "RETURNING kind, uid, extract(epoch FROM expires) AS expires", challenge)
        return (row["kind"], row["uid"], float(row["expires"])) if row else None

    async def add_key(self, key):
        await self.pool.execute(
            "INSERT INTO restore_keys (cred_id, uid, public_key, sign_count, created, last_used) "
            "VALUES ($1, $2, $3, $4, to_timestamp($5), to_timestamp($6)) "
            "ON CONFLICT (cred_id) DO UPDATE SET uid = EXCLUDED.uid, public_key = EXCLUDED.public_key, "
            "sign_count = EXCLUDED.sign_count, created = EXCLUDED.created, last_used = EXCLUDED.last_used, revoked_at = NULL",
            key.cred_id, key.uid, key.public_key, key.sign_count, key.created, key.last_used)

    @staticmethod
    def _key(row) -> Key:
        return Key(row["cred_id"], row["uid"], bytes(row["public_key"]), int(row["sign_count"]),
                   float(row["created"]), float(row["last_used"]),
                   None if row["revoked_at"] is None else float(row["revoked_at"]))

    _COLS = ("cred_id, uid, public_key, sign_count, extract(epoch FROM created) AS created, "
             "extract(epoch FROM last_used) AS last_used, extract(epoch FROM revoked_at) AS revoked_at")

    async def get_key(self, cred_id):
        row = await self.pool.fetchrow(f"SELECT {self._COLS} FROM restore_keys WHERE cred_id = $1", cred_id)
        return self._key(row) if row else None

    async def live_keys(self, uid):
        rows = await self.pool.fetch(
            f"SELECT {self._COLS} FROM restore_keys WHERE uid = $1 AND revoked_at IS NULL", uid)
        return [self._key(r) for r in rows]

    async def touch(self, cred_id, sign_count, now):
        await self.pool.execute(
            "UPDATE restore_keys SET sign_count = $2, last_used = to_timestamp($3) WHERE cred_id = $1",
            cred_id, sign_count, now)

    async def revoke(self, uid, cred_id, now):
        result = await self.pool.execute(
            "UPDATE restore_keys SET revoked_at = to_timestamp($3) "
            "WHERE uid = $1 AND revoked_at IS NULL AND ($2::text IS NULL OR cred_id = $2)",
            uid, cred_id, now)
        return int(result.split()[-1])

    async def revoke_idle(self, before, now):
        result = await self.pool.execute(
            "UPDATE restore_keys SET revoked_at = to_timestamp($2) "
            "WHERE revoked_at IS NULL AND last_used < to_timestamp($1)", before, now)
        return int(result.split()[-1])


class RestoreKeys:
    def __init__(self, store, origins: List[str], rp_id: str = RP_ID, clock: Callable[[], float] = time.time):
        self.store = store
        self.origins = origins
        self.rp_id = rp_id
        self.clock = clock

    async def _new_challenge(self, kind: str, uid: Optional[str], ttl: int) -> str:
        challenge = b64url(secrets.token_bytes(32))
        await self.store.put_challenge(challenge, kind, uid, self.clock() + ttl)
        return challenge

    async def _spend_challenge(self, response: dict, kind: str) -> Tuple[str, Optional[str]]:
        try:
            client = json.loads(_unb64url(response["response"]["clientDataJSON"]))
            challenge = client["challenge"]
        except Exception:
            raise RestoreError("verify")
        found = await self.store.take_challenge(challenge)
        if found is None:
            raise RestoreError("challenge")
        found_kind, uid, expires = found
        if found_kind != kind or expires < self.clock():
            raise RestoreError("challenge")
        return challenge, uid

    async def registration_options(self, uid: str, email: str, name: str) -> dict:
        challenge = await self._new_challenge("reg", uid, REG_TTL)
        keys = await self.store.live_keys(uid)
        return {
            "challenge": challenge,
            "rp": {"id": self.rp_id, "name": RP_NAME},
            "user": {"id": user_handle(uid), "name": email or uid, "displayName": name or email or uid},
            "pubKeyCredParams": [{"type": "public-key", "alg": -7}],
            "attestation": "none",
            "excludeCredentials": [{"id": k.cred_id, "type": "public-key"} for k in keys],
            "authenticatorSelection": {"requireResidentKey": True, "residentKey": "required", "userVerification": "required"},
        }

    async def finish_registration(self, uid: str, response_json: str) -> str:
        response = _parse(response_json)
        challenge, owner = await self._spend_challenge(response, "reg")
        if owner != uid:
            raise RestoreError("owner")
        try:
            # Ключ заводится молча, без касания: флагам присутствия и проверки
            # пользователя тут не на что опираться, человек уже вошёл нашим токеном.
            verified = verify_registration_response(
                credential=response, expected_challenge=_unb64url(challenge), expected_rp_id=self.rp_id,
                expected_origin=self.origins, require_user_presence=False, require_user_verification=False)
        except InvalidRegistrationResponse:
            raise RestoreError("verify")
        now = self.clock()
        cred_id = b64url(verified.credential_id)
        await self.store.add_key(Key(cred_id, uid, verified.credential_public_key, verified.sign_count, now, now))
        keys = sorted(await self.store.live_keys(uid), key=lambda k: k.last_used)
        for old in keys[:max(0, len(keys) - MAX_KEYS)]:
            await self.store.revoke(uid, old.cred_id, now)
        return cred_id

    async def login_options(self) -> dict:
        challenge = await self._new_challenge("login", None, LOGIN_TTL)
        return {"challenge": challenge, "allowCredentials": [], "rpId": self.rp_id, "userVerification": "preferred"}

    async def finish_login(self, response_json: str) -> str:
        response = _parse(response_json)
        challenge, _ = await self._spend_challenge(response, "login")
        key = await self.store.get_key(str(response.get("id", "")))
        if key is None:
            raise RestoreError("unknown")
        if key.revoked_at is not None:
            raise RestoreError("revoked")
        if response.get("response", {}).get("userHandle") != user_handle(key.uid):
            raise RestoreError("owner")
        try:
            verified = verify_authentication_response(
                credential=response, expected_challenge=_unb64url(challenge), expected_rp_id=self.rp_id,
                expected_origin=self.origins, credential_public_key=key.public_key,
                credential_current_sign_count=key.sign_count, require_user_verification=False)
        except InvalidAuthenticationResponse:
            raise RestoreError("verify")
        await self.store.touch(key.cred_id, verified.new_sign_count, self.clock())
        return key.uid

    async def is_alive(self, uid: str, cred_id: str) -> bool:
        """Ключ этого человека и не отозван (смена пароля гасит ключи сама)."""
        key = await self.store.get_key(cred_id)
        return key is not None and key.uid == uid and key.revoked_at is None

    async def revoke(self, uid: str, cred_id: Optional[str] = None) -> int:
        return await self.store.revoke(uid, cred_id, self.clock())

    async def revoke_idle(self) -> int:
        now = self.clock()
        return await self.store.revoke_idle(now - IDLE_DAYS * 86400, now)


def _parse(response_json: str) -> dict:
    try:
        data = json.loads(response_json)
        assert isinstance(data, dict)
        return data
    except Exception:
        raise RestoreError("verify")

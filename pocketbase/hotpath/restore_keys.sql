-- Ключи восстановления входа (Restore Credentials, Android) — restore_keys.py.
-- Применять: psql "$HOTPATH_PG_DSN" -f restore_keys.sql (повторный запуск безопасен).

CREATE TABLE IF NOT EXISTS restore_keys (
    cred_id     text PRIMARY KEY,
    uid         text NOT NULL,
    public_key  bytea NOT NULL,
    sign_count  bigint NOT NULL DEFAULT 0,
    created     timestamptz NOT NULL DEFAULT now(),
    last_used   timestamptz NOT NULL DEFAULT now(),
    revoked_at  timestamptz
);
CREATE INDEX IF NOT EXISTS restore_keys_uid ON restore_keys (uid) WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS restore_keys_idle ON restore_keys (last_used) WHERE revoked_at IS NULL;

CREATE TABLE IF NOT EXISTS restore_challenges (
    challenge  text PRIMARY KEY,
    kind       text NOT NULL,
    uid        text,
    expires    timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS restore_challenges_expires ON restore_challenges (expires);

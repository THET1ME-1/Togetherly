-- Корзина воспоминаний (22.12.2026, обращение 789): у пары пропали 39 записей
-- вместе с фото, и узнать, кто и когда их стёр, было нечем. Удаление теперь
-- кладёт сюда запись целиком: кто удалил, когда и чем. Живёт 30 дней, потом
-- стирает `tools/memory_trash.py purge`. Файлы — в `media_trash` (SQLite).
--
-- Откат: сперва вернуть прежний hotpath.py, потом DROP TABLE memories_trash;
CREATE TABLE IF NOT EXISTS memories_trash (
  id          text NOT NULL,
  group_id    text NOT NULL,
  author_uid  text NOT NULL,
  deleted_by  text NOT NULL,
  deleted_at  timestamptz NOT NULL DEFAULT now(),
  client      text NOT NULL DEFAULT '',
  record      jsonb NOT NULL,
  PRIMARY KEY (id, deleted_at)
);
CREATE INDEX IF NOT EXISTS memories_trash_group ON memories_trash (group_id, deleted_at);
CREATE INDEX IF NOT EXISTS memories_trash_at ON memories_trash (deleted_at);

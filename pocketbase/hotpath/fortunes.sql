-- Гадание (24.12.2026). Одна строка — одно гадание пары: вопрос, камни, карты
-- обоих, отметка «сбылось», запись и звёзды, которые оно зажгло на небе пары.
-- Рисунки, фразы и правила ответа живут на странице togetherly.day/fortune,
-- здесь только то, что произошло. Маршрут — POST /api/fortune (fortune.py).
--
-- Откат: DROP TABLE fortunes; DROP TABLE fortune_pairs;
CREATE TABLE IF NOT EXISTS fortunes (
  id        text PRIMARY KEY,
  group_id  text NOT NULL,
  uid       text NOT NULL,            -- кто спросил
  ask       text NOT NULL DEFAULT '',
  stones    jsonb NOT NULL DEFAULT '[]',
  cards     jsonb NOT NULL DEFAULT '[]',  -- [{id, w: uid, k: камень, r: 1 — вверх ногами}]
  stars     jsonb NOT NULL DEFAULT '[]',  -- [{f: 1 — первая за день, ra, de, m}]
  day       date NOT NULL,            -- день спросившего
  mark      smallint NOT NULL DEFAULT 0,  -- 1 сбылось, -1 не сбылось
  note      text NOT NULL DEFAULT '',
  photo     text NOT NULL DEFAULT '',
  created   timestamptz NOT NULL DEFAULT now(),
  updated   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS fortunes_group_created ON fortunes (group_id, created DESC);
CREATE INDEX IF NOT EXISTS fortunes_group_day ON fortunes (group_id, day);
-- Общее у пары: колода, увиденные карты, рубашка и стол.
CREATE TABLE IF NOT EXISTS fortune_pairs (
  group_id  text PRIMARY KEY,
  deck      jsonb NOT NULL DEFAULT '{}',
  got       jsonb NOT NULL DEFAULT '[]',
  back      text NOT NULL DEFAULT '',
  tbl       text NOT NULL DEFAULT '',
  pushed    timestamptz,
  updated   timestamptz NOT NULL DEFAULT now()
);

-- Кто уже открывал гадание: только их и зовём пушем. Таблицей, а не колонкой:
-- ALTER ждал бы конца ночной копии базы (4:50) и держал бы за собой чтение.
CREATE TABLE IF NOT EXISTS fortune_seen (
  uid  text PRIMARY KEY,
  at   timestamptz NOT NULL DEFAULT now()
);

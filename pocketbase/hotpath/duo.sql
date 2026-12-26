-- Совместимость (27.12.2026): даты, вписанные за партнёра, звёзды пары и раунды
-- «кто из вас». Правила — duo.py, маршрут — тот же POST /api/fortune.
-- Кто сейчас за столом, в базе не лежит: это память процесса hotpath.
--
-- Откат: DROP TABLE duo_rounds; DROP TABLE duo_pairs;
CREATE TABLE IF NOT EXISTS duo_pairs (
  group_id  text PRIMARY KEY,
  dates     jsonb NOT NULL DEFAULT '{}',  -- {uid: ГГГГ-ММ-ДД} — вписал партнёр, в профиль не идёт
  won       jsonb NOT NULL DEFAULT '{}',  -- {сфера: звёзд}
  updated   timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS duo_rounds (
  id        text PRIMARY KEY,
  group_id  text NOT NULL,
  uid       text NOT NULL,                -- кто начал
  k         text NOT NULL,                -- сфера
  q         jsonb NOT NULL,               -- номера трёх вопросов
  answers   jsonb NOT NULL DEFAULT '{}',  -- {uid: [uid, uid, uid]}
  seen      jsonb NOT NULL DEFAULT '{}',  -- кто уже смотрел сверку
  done      boolean NOT NULL DEFAULT false,
  day       date NOT NULL,
  created   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS duo_rounds_group ON duo_rounds (group_id, created DESC);
-- Незаконченный раунд в сфере у пары один: начали вдвоём разом — вопросы общие
CREATE UNIQUE INDEX IF NOT EXISTS duo_rounds_open ON duo_rounds (group_id, k) WHERE NOT done;

-- Карта дня: кто её сегодня открыл. Сама карта — счёт страницы по номеру пары и числу.
CREATE TABLE IF NOT EXISTS fortune_days (
  group_id  text NOT NULL,
  day       date NOT NULL,
  uid       text NOT NULL,
  at        timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (group_id, day, uid)
);

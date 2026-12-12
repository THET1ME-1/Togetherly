-- Вложения сообщений чата (скрепка, 12.12.2026): {"items": [...], "auto": bool},
-- разбор — chat_attachments.py. NULL — сообщение без вложений.
--
-- Колонка без умолчания — ALTER мгновенный, таблицу (5,1 млн строк) не
-- переписывает. Индекс для «Медиа чата» и счёта — отдельным файлом
-- `chat_attachments_index.sql`, CONCURRENTLY: обычный CREATE INDEX остановил
-- бы запись в чат на время стройки.
--
-- Откат:
--   DROP INDEX IF EXISTS idx_chat_messages_attachments;
--   ALTER TABLE chat_messages DROP COLUMN attachments;

ALTER TABLE chat_messages ADD COLUMN IF NOT EXISTS attachments jsonb;

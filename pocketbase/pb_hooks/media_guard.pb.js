/// <reference path="../pb_data/types.d.ts" />

// Файл, который держит живое сообщение чата, не удаляется (скрепка,
// 12.12.2026). «В воспоминания» из просмотра кладёт в запись воспоминания ту
// же ссылку `pb://media/<id>/…`, что лежит во вложении, и удаление такого
// воспоминания стирало бы фото и в чате. Обратную сторону (удаление
// сообщения при живом воспоминании) стережёт hotpath (`_убрать_файлы_чата`).
//
// Файл воспоминания уходит в корзину на 30 дней (22.12.2026, обращение 789):
// строка `media` переезжает в `media_trash` прямым SQL, поэтому PocketBase не
// стирает сам файл в бакете, а ссылка на него перестаёт открываться. Стирает
// файл `tools/memory_trash.py purge` через 30 дней, возвращает — `restore`.
// Удаление суперпользователем (модерация) идёт мимо корзины, сразу насовсем.
//
// Спрашиваем hotpath (`/internal/media-in-chat`, Postgres). Не ответил за
// 2 с — судим по виду файла, зависший hotpath не должен держать удаления.
onRecordDeleteRequest((e) => {
  let isSuper = false;
  try {
    isSuper = !!(e.auth && e.auth.collection() && e.auth.collection().name === "_superusers");
  } catch (_) {
    isSuper = false;
  }
  if (!isSuper) {
    let used = false;
    const kind = e.record.getString("kind");
    let memory = kind === "memories" || kind === "memory";
    try {
      const res = $http.send({
        url: "http://127.0.0.1:8120/internal/media-in-chat",
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ id: e.record.id, group: e.record.getString("group_id") }),
        timeout: 2,
      });
      used = res.statusCode === 200 && res.json && res.json.used === true;
      if (res.statusCode === 200 && res.json && res.json.memory === true) memory = true;
    } catch (_) {
      used = false;
    }
    if (used) throw new BadRequestError("file is still used in the chat");

    if (memory) {
      let moved = false;
      try {
        const args = { id: e.record.id, by: e.auth ? e.auth.id : "", at: new Date().toISOString() };
        $app.runInTransaction((tx) => {
          tx.db().newQuery(
            "INSERT OR REPLACE INTO media_trash (id, uid, group_id, kind, src, file, deleted_by, deleted_at) " +
            "SELECT id, uid, group_id, kind, src, file, {:by}, {:at} FROM media WHERE id = {:id}",
          ).bind(args).execute();
          tx.db().newQuery("DELETE FROM media WHERE id = {:id}").bind({ id: args.id }).execute();
        });
        moved = true;
      } catch (err) {
        // Корзина не приняла — удаляем, как просил человек.
        $app.logger().error("корзина файлов: не приняла", "id", e.record.id, "err", String(err));
      }
      if (moved) return e.noContent(204);
    }
  }
  e.next();
}, "media");

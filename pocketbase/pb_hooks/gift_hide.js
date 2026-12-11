// Убрать подарок с полки и вернуть обратно (11.12.2026, письмо Nesso:
// «в профиле подарок от бывшего партнёра, не желаю его видеть»).
//
// Запись подарка не стирается: на неё опираются статистика пары и повтор
// отправки (`/api/gifts/send` узнаёт повтор по номеру записи и без неё списал
// бы монеты второй раз). Вместо этого `hidden = true`: такую запись видит
// только сам получатель (правило чтения коллекции и hotpath), приложение
// держит её в списке «Скрытые», откуда её можно вернуть.
//
// Скрытие меняет ТОЛЬКО отметку: ни состояние, ни монеты. Проводить
// неотвеченный подарок как отказ с возвратом нельзя: «убрать» и «вернуть»
// подряд дали бы дарителю всю цену, а подарок остался бы на полке.
// Спрятанный неотвеченный подарок доживает свой срок как проигнорированный.
//
// Маршрут — gift_hide.pb.js, здесь только правила.

// Сколько номеров за один запрос: «убрать все подарки от человека» у давней
// пары — сотни записей. Приложение шлёт пачками этого размера.
const MAX_IDS = 500;

// Номера из строки через запятую: только номера PocketBase, без повторов.
function parseIds(raw) {
  const out = [];
  const seen = {};
  const parts = String(raw || "").split(",");
  for (let i = 0; i < parts.length && out.length < MAX_IDS; i++) {
    const id = parts[i].trim();
    if (!/^[a-z0-9]{15}$/.test(id) || seen[id]) continue;
    seen[id] = true;
    out.push(id);
  }
  return out;
}

// Каким записям `gifts` поменять отметку. Записи — простые объекты с полями
// id, recipient_uid, hidden. Чужое не трогается (`foreign` — сколько таких),
// повтор запроса ничего не меняет.
function plan(gifts, uid, hidden) {
  const changes = [];
  let foreign = 0;
  for (let i = 0; i < gifts.length; i++) {
    const g = gifts[i];
    if (!uid || g.recipient_uid !== uid) {
      foreign++;
      continue;
    }
    if (Boolean(g.hidden) === hidden) continue;
    changes.push({ id: g.id, hidden: hidden });
  }
  return { changes: changes, foreign: foreign };
}

module.exports = { MAX_IDS, parseIds, plan };

/* Место остановки и «Досмотрели» (TOG-126, TOG-128).
 *
 * Страница рассказывает приложению, докуда досмотрели (`watchProgress`):
 * оно кладёт секунду в историю пары, и завтра фильм продолжается оттуда. А
 * когда фильм кончился, поверх кадра встаёт карточка: реакции за вечер,
 * «В воспоминания» и следующий из списка «Что посмотрим».
 *
 * Короткий ролик ничего не предлагает: карточка после каждого клипа злила бы.
 * Проверяет tests/room-finish.test.js.
 */
window.RoomFinish = (() => {
  'use strict';

  const TELL_MS = 30000;        // как часто пишем место
  const START = 60;             // раньше этой секунды продолжать нечего
  const LONG = 8 * 60;          // с этой длины просмотр считаем фильмом

  /** [room]: `time()`, `length()`, `playing()`, `lead()`, `url()`, `title()`,
   *  `together()` — партнёр был в комнате, `app(name, data)` — мост,
   *  `next()` — первый в очереди, `top()`, `shared()`, `words()` — реакции, `play(url)`, `send(type, data)`. */
  return function create(room) {
    const $ = (sel) => document.querySelector(sel);
    let told = -1;
    let saved = false;
    let next = null;

    function tell(done) {
      const at = done ? 0 : Math.round(room.time());
      if (!room.url() || (!done && at < START) || at === told) return;
      told = at;
      room.app('watchProgress', { url: room.url(), at, length: Math.round(room.length()), done: !!done, title: room.title() });
    }

    const two = (n) => String(n).padStart(2, '0');
    const clock = (s) => (s >= 3600 ? Math.floor(s / 3600) + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60);

    const hide = () => { $('#finish').hidden = true; };

    /** true — карточка встала, следующий ролик ждёт решения в ней. */
    async function show() {
      tell(true);
      if (room.length() < LONG || !room.together()) return false;
      const reply = await room.app('watchFinished', { url: room.url() });
      // Приложение без этого пункта молчит; в браузере сохранять некуда.
      const can = !!reply && reply.save === true;
      next = room.next();
      const top = room.top();
      $('#finishMoods').innerHTML = top.map((m) => `<span><img src="react/${m.id}.webp" alt="" width="40" height="40"> ${m.n}</span>`).join('');
      $('#finishMoods').hidden = !top.length;
      const both = room.shared();
      $('#finishBoth').hidden = !both.length;
      $('#finishBothRow').innerHTML = both.map((m) => `<span><img src="react/${m.id}.webp" alt="" width="32" height="32"> ${clock(m.at)}</span>`).join('');
      // Показать нечего (браузер, прежняя сборка, ни одной реакции) — не мешаем.
      if (!top.length && !can && !next) return false;
      $('#finishSave').hidden = !can || saved;
      $('#finishNext').hidden = !next;
      if (next) $('#finishNextName').textContent = next.title || next.url;
      $('#finish').hidden = false;
      return true;
    }

    async function save() {
      const btn = $('#finishSave');
      btn.disabled = true;
      const reply = await room.app('watchSave', { url: room.url(), title: room.title(), moods: room.words() });
      btn.disabled = false;
      if (!reply || reply.ok !== true) { room.note(RoomWords.t('saveFailed')); return; }
      kept();
      room.send('kept');
      room.note(RoomWords.t('saved'));
    }

    /** Воспоминание одно на двоих: сохранил партнёр — моя кнопка уходит. */
    function kept() { saved = true; $('#finishSave').hidden = true; }

    function mount() {
      setInterval(() => { if (room.playing() && (room.lead() || !room.together())) tell(false); }, TELL_MS);
      document.addEventListener('visibilitychange', () => { if (document.hidden) tell(false); });
      $('#finishClose').addEventListener('click', hide);
      $('#finishSave').addEventListener('click', save);
      $('#finishNext').addEventListener('click', () => { const n = next; hide(); if (n) room.play(n); });
    }

    return {
      mount,
      ended: () => show(),
      paused: () => { if (room.lead() || !room.together()) tell(false); },
      kept,
      hide,
      reset() { told = -1; saved = false; next = null; hide(); },
    };
  };
})();

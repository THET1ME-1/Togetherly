/* Ждём того, у кого видео догружается (TOG-130).
 *
 * У одного видео встало на загрузку — у второго раньше оно шло дальше, а
 * потом комната перематывала отставшего и сеть захлёбывалась снова. Теперь
 * второй ждёт на паузе и видит, кого ждёт.
 *
 * Правила, чтобы ожидание не мешало сильнее загрузки:
 *  - короткую заминку (меньше SLOW_MS) никто не замечает;
 *  - ждём не дольше MAX_MS, и всегда можно нажать «Смотреть дальше»;
 *  - плохая сеть: после MANY остановок за MANY_MS больше не ждём, пока окно не
 *    пройдёт, иначе фильм дёргался бы каждые несколько секунд;
 *  - нажал кто-нибудь «играть» или «пауза» — ожидание кончилось.
 *
 * Плееры говорят о загрузке по-своему, это переводит room.js и зовёт
 * `mine(true|false)`. Проверяет tests/room-waiting.test.js.
 */
window.RoomWaiting = (() => {
  'use strict';

  const SLOW_MS = 900;
  const MAX_MS = 20000;
  const MANY = 4;
  const MANY_MS = 120000;

  /** [room]: `pause()`, `play()`, `playing()`, `send(on)`, `show(view)` —
   *  view: `null`, `{ who: 'me' }` или `{ who: 'peer', name }`. */
  return function create(room) {
    let slow = 0;           // таймер «это уже не заминка»
    let told = false;       // комната знает, что я гружусь
    let peer = '';          // кого ждём (имя; пусто — без имени)
    let held = false;       // фильм остановили мы, а не человек
    let limit = 0;
    let holds = [];

    const view = () => room.show(held ? { who: 'peer', name: peer } : told ? { who: 'me' } : null);

    /** Отпустить фильм; [play] — включить его обратно. */
    const release = (play) => {
      clearTimeout(limit);
      if (!held) return;
      held = false;
      view();
      if (play) room.play();
    };

    return {
      held: () => held,

      /** Мой плеер встал на загрузку или пошёл дальше. */
      mine(on) {
        clearTimeout(slow);
        if (on && !told) {
          slow = setTimeout(() => { told = true; room.send(true); view(); }, SLOW_MS);
        } else if (!on && told) {
          told = false;
          room.send(false);
          view();
        }
      },

      /** Партнёр сообщил о своей загрузке. */
      theirs(on, name) {
        if (!on) { release(true); return; }
        if (held || !room.playing()) return;
        const now = Date.now();
        holds = holds.filter((t) => now - t < MANY_MS);
        if (holds.length >= MANY) return;
        holds.push(now);
        held = true;
        peer = String(name || '');
        room.pause();
        view();
        limit = setTimeout(() => release(true), MAX_MS);
      },

      /** «Смотреть дальше» или партнёр вышел. */
      skip: () => release(true),

      /** Человек сам нажал «играть» или «пауза», свой или с той стороны. */
      touched: () => release(false),

      /** Ролик сменили: прежнее ожидание ни к чему. */
      reset() {
        clearTimeout(slow);
        if (told) { told = false; room.send(false); }
        release(false);
        holds = [];
        view();
      },
    };
  };
})();

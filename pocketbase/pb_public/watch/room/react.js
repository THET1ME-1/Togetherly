/* Реакции на кадре (TOG-127): котики «Моти» и Ту.
 *
 * Нажал — картинка мягко поднимается по кадру у обоих: свои справа, партнёра
 * слева. Каждая помнит секунду фильма, и на экране «Досмотрели» видно, чем
 * вы отвечали чаще всего. Сервер ничего не хранит: реакция — сообщение
 * канала, как реплика чата.
 *
 * Проверяет tests/room-react.test.js.
 */
window.RoomReact = (() => {
  'use strict';

  const MOODS = ['laugh', 'love', 'kiss', 'surprise', 'fear', 'very_sad'];
  const IDS = ['moti', 'tu'].flatMap((who) => MOODS.map((mood) => who + '_' + mood));
  const GAP_MS = 160;         // чаще палец не засчитываем
  const FLY_MS = 3000;
  const ON_SCREEN = 10;       // больше разом не рисуем: кадр надо видеть
  const KEEP = 300;
  const NEAR = 12;            // секунд между ответами, чтобы счесть их общими

  const picture = (id) => 'react/' + id + '.webp';

  /** [room]: `time()` — секунда фильма, `send(id, at)` — партнёру. */
  return function create(room) {
    const $ = (sel) => document.querySelector(sel);
    const moments = [];
    let last = 0;

    const calm = () => matchMedia('(prefers-reduced-motion: reduce)').matches;

    function fly(id, mine) {
      const layer = $('#fly');
      if (!layer || layer.childElementCount >= ON_SCREEN) return;
      const img = new Image();
      img.src = picture(id);
      img.alt = '';
      // Свои у правого края, партнёра у левого: видно, кто смеётся.
      img.style.left = (mine ? 62 + Math.random() * 24 : 6 + Math.random() * 24) + '%';
      layer.appendChild(img);
      const sway = (Math.random() < 0.5 ? -1 : 1) * (8 + Math.random() * 10);
      const rise = layer.clientHeight * (0.55 + Math.random() * 0.2);
      const at = (y, x, scale, opacity, offset) => ({
        transform: `translate(${x}px, ${-y}px) scale(${scale})`, opacity, offset,
      });
      const steps = calm()
        ? [{ opacity: 0 }, { opacity: 1, offset: 0.1 }, { opacity: 1, offset: 0.8 }, { opacity: 0 }]
        : [at(0, 0, 0.6, 0, 0), at(rise * 0.14, sway * 0.4, 1, 1, 0.14), at(rise * 0.55, sway, 1, 1, 0.55),
          at(rise * 0.86, -sway * 0.3, 1, 0.9, 0.84), at(rise, -sway * 0.5, 0.96, 0, 1)];
      img.animate(steps, { duration: FLY_MS, easing: 'linear', fill: 'both' }).onfinish = () => img.remove();
    }

    function add(id, at, mine) {
      if (!IDS.includes(id)) return;
      moments.push({ id, at: Math.max(0, Math.round(at) || 0), mine });
      if (moments.length > KEEP) moments.shift();
      fly(id, mine);
    }

    function press(id) {
      const now = performance.now();
      if (now - last < GAP_MS) return;
      last = now;
      const at = room.time();
      add(id, at, true);
      room.send(id, at);
    }

    const open = () => !$('#reactBox').hidden;
    function toggle(on) {
      $('#reactBox').hidden = !on;
      ['#react', '#cinReact'].forEach((s) => $(s).setAttribute('aria-expanded', String(on)));
    }

    function mount() {
      const box = $('#reactBox');
      box.innerHTML = IDS.map((id) =>
        `<button type="button" data-react="${id}"><img src="${picture(id)}" alt="" width="44" height="44" loading="lazy"></button>`).join('');
      // Подпись для читалки: настроение, а не имя файла.
      box.querySelectorAll('button').forEach((b) =>
        b.setAttribute('aria-label', RoomWords.t('mood_' + b.dataset.react.replace(/^(moti|tu)_/, ''))));
      ['#react', '#cinReact'].forEach((s) => $(s).addEventListener('click', () => toggle(!open())));
      box.addEventListener('click', (e) => {
        const btn = e.target.closest('[data-react]');
        if (btn) press(btn.dataset.react);
      });
      // Касание мимо закрывает, касание по ряду — нет: смеются сериями.
      document.addEventListener('pointerdown', (e) => {
        if (open() && !e.target.closest('#reactBox, #react, #cinReact')) toggle(false);
      }, true);
    }

    return {
      mount,
      theirs: (id, at) => add(String(id || ''), Number(at), false),
      /** Чем отвечали чаще всего: `[{id, n}]`, до трёх. */
      top() {
        const count = {};
        moments.forEach((m) => { count[m.id] = (count[m.id] || 0) + 1; });
        return Object.entries(count).map(([id, n]) => ({ id, n })).sort((a, b) => b.n - a.n).slice(0, 3);
      },
      /** Места, где на одно и то же ответили оба: `[{id, at}]`, до трёх,
       *  в порядке фильма. Рядом — в пределах NEAR секунд. */
      shared() {
        const out = [];
        moments.filter((m) => m.mine).forEach((m) => {
          const mood = m.id.split('_').slice(1).join('_');
          const both = moments.some((x) => !x.mine && x.id.endsWith('_' + mood) && Math.abs(x.at - m.at) <= NEAR);
          if (both && !out.some((o) => Math.abs(o.at - m.at) <= 60)) out.push({ id: m.id, at: m.at });
        });
        return out.sort((a, b) => a.at - b.at).slice(0, 3);
      },
      /** То же словами, для записи в воспоминаниях: «Смешно 3 · Люблю 2». */
      words() {
        const count = {};
        moments.forEach((m) => { const mood = m.id.split('_').slice(1).join('_'); count[mood] = (count[mood] || 0) + 1; });
        return Object.entries(count).sort((a, b) => b[1] - a[1]).slice(0, 3)
          .map(([mood, n]) => RoomWords.t('mood_' + mood) + ' ' + n).join(' · ');
      },
      reset: () => { moments.length = 0; },
      close: () => toggle(false),
      picture,
    };
  };
})();

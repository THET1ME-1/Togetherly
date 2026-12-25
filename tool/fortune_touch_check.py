#!/usr/bin/env python3
"""Гадание настоящим пальцем: 12 замечаний владельца 24.12.2026.

    python3 tool/fortune_touch_check.py

Нужны эмулятор или телефон с профильной сборкой (`--profile`), вход тестовой
парой и websockets. Палец — `adb input swipe` и `motionevent`: он проходит тем
же путём, что у человека (Android → окно → страница). Прошлая проверка трогала
страницу нажатиями и не заметила, что движение пальца до неё не доходит.
Состояние страницы читается через отладку WebView.
"""
import json
import re
import subprocess
import sys
import time
import urllib.request

from websockets.sync.client import connect

ADB = "/home/alelx/Android/Sdk/platform-tools/adb"
PKG = "com.togetherly.love"
bad = []


def sh(c):
    return subprocess.run([ADB, "shell", c], capture_output=True, text=True).stdout


class Page:
    """Окно страницы через отладку WebView."""

    def __init__(self, port=9336):
        pid = sh(f"pidof {PKG}:fortune").split()[0]  # стол живёт в своём процессе
        subprocess.run([ADB, "forward", f"tcp:{port}", f"localabstract:webview_devtools_remote_{pid}"], stdout=subprocess.DEVNULL)
        for _ in range(60):
            pages = [p for p in json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/json")) if "/fortune/" in p["url"]]
            if pages:
                break
            time.sleep(.5)
        self.ws = connect(pages[0]["webSocketDebuggerUrl"].replace("localhost", "127.0.0.1"), max_size=None, origin=None)
        self.n, self.errors = 0, []
        self("Runtime.enable")

    def __call__(self, method, **params):
        self.n += 1
        self.ws.send(json.dumps({"id": self.n, "method": method, "params": params}))
        while True:
            r = json.loads(self.ws.recv(timeout=60))
            if r.get("method") == "Runtime.exceptionThrown":
                self.errors.append(r["params"]["exceptionDetails"].get("exception", {}).get("description", "?")[:200])
            if r.get("id") == self.n:
                return r.get("result")

    def js(self, code):
        r = self("Runtime.evaluate", expression=code, awaitPromise=True, returnByValue=True)
        if "exceptionDetails" in r:
            raise RuntimeError(r["exceptionDetails"]["exception"].get("description", "")[:300])
        return r["result"].get("value")

    def wait(self, code, sec=20):
        t = time.time()
        while not self.js(code):
            if time.time() - t > sec:
                raise TimeoutError(code)
            time.sleep(.05)
        return time.time() - t


def check(name, ok, detail=""):
    print(("✓ " if ok else "✗ ") + name + (f" — {detail}" if detail != "" else ""))
    if not ok:
        bad.append(name)


def main():
    w, h = map(int, re.search(r"(\d+)x(\d+)\s*$", sh("wm size")).groups())
    sh(f"am force-stop {PKG}; am start -n {PKG}/.MainActivity")
    time.sleep(16)
    sh(f"am start -n {PKG}/.MainActivity -a android.intent.action.VIEW -d loveapp://open/chest")
    time.sleep(6)
    p = Page()
    p.wait("window.__g&&document.documentElement.dataset.ready==1", 60)
    time.sleep(6)
    k = w / p.js("innerWidth")

    def pt(sel=None, x=None, y=None):
        """Точка экрана: середина элемента или место на сцене 390×844."""
        if sel:
            r = p.js(f"(()=>{{const r=document.querySelector({json.dumps(sel)}).getBoundingClientRect();return[r.x+r.width/2,r.y+r.height/2]}})()")
        else:
            r = p.js(f"(()=>{{const r=document.getElementById('st').getBoundingClientRect();return[r.x+{x}/390*r.width,r.y+{y}/844*r.height]}})()")
        return int(r[0] * k), int(r[1] * k)

    def tap(sel=None, **at):
        x, y = pt(sel, **at)
        sh(f"input tap {x} {y}")

    def swipe(x0, y0, x1, y1, ms=500):
        a, b = pt(x=x0, y=y0), pt(x=x1, y=y1)
        sh(f"input swipe {a[0]} {a[1]} {b[0]} {b[1]} {ms}")

    state = lambda: p.js("__g.state")
    # отметка времени: палец лёг → страница показала (без цены самой команды adb)
    p.js("addEventListener('pointerdown',e=>{window.__td=performance.now();window.__lag=Math.max(window.__lag||0,performance.now()-e.timeStamp)},true);1")

    # 1. переход начинается сразу
    p.js("window.__in=0;(()=>{const f=()=>{document.querySelector('#st').classList.contains('pz')&&!window.__in?window.__in=performance.now():requestAnimationFrame(f)};requestAnimationFrame(f)})();1")
    x = int(w * .635)
    t0 = time.time()
    sh(f"input tap {x} {int(h * .082)}")
    p.wait("window.__in>0", 10)
    lag = time.time() - t0
    check("1. переход начинается сразу после нажатия", lag < .9, f"{lag:.2f} с вместе с командой adb")
    p.wait("['ask','rest'].includes(__g.state)", 15)
    time.sleep(1.2)
    if state() == "rest":
        tap("#plankB")
        p.wait("__g.state=='ask'", 10)
        time.sleep(.8)

    # 2. шар гладится, а нажатие по листку до него не доходит
    # следы пальца живут на шаре доли секунды и переписываются каждый кадр
    p.js("window.__rub=0;(()=>{let l=null;const f=()=>{const r=__g.ball.rub,e=r[r.length-1];if(e&&e!==l&&!(l&&e.x===l.x&&e.y===l.y)){window.__rub++;l=e}requestAnimationFrame(f)};f()})();1")
    swipe(150, 290, 245, 350, 500)
    n = p.js("window.__rub")
    check("2. шар гладится пальцем", n > 5, f"следов {n}")
    tap("#q")
    time.sleep(1.6)
    before = p.js("[window.__rub,document.querySelector('#gag').width]")
    tap("#q")
    swipe(100, 330, 290, 335, 250)
    time.sleep(.4)
    after = p.js("[window.__rub,document.querySelector('#gag').width]")
    check("11. касания поля вопроса не трогают шар", before == after, f"{before} → {after}")
    sh("input text Ping; input keyevent 66")

    # 4. камень → тасовка: ждать нечего
    p.wait("__g.state=='stone'", 6)
    time.sleep(.6)
    p.js("window.__mx=0;(()=>{const f=()=>{__g.state=='mix'?window.__mx=performance.now():requestAnimationFrame(f)};f()})();1")
    tap("[data-k=love]")
    p.wait("window.__mx>0", 10)
    d = p.js("(window.__mx-window.__td)/1000")
    check("4. карты можно мешать почти сразу после камня", d < 1.6, f"{d:.2f} с, полёт камня внутри")
    x0 = p.js("[...document.querySelectorAll('.slab')].map(e=>e.style.transform).join()")
    swipe(90, 640, 300, 740, 500)
    check("4. карты едут за пальцем", x0 != p.js("[...document.querySelectorAll('.slab')].map(e=>e.style.transform).join()"))
    for _ in range(4):
        if state() == "mix":
            swipe(300, 640, 90, 740, 600)
    p.wait("__g.state=='fan'", 12)
    time.sleep(1.2)

    # 10. веер листается
    f0 = p.js("document.querySelector(\"#fan [data-j='0']\").style.transform")
    a, b = pt(x=300, y=775), pt(x=150, y=775)
    sh(f"input swipe {a[0]} {a[1]} {b[0]} {b[1]} 350")
    f1 = p.js("document.querySelector(\"#fan [data-j='0']\").style.transform")
    check("10. веер карт листается пальцем", f0 != f1 and state() == "fan", f"состояние {state()}")
    time.sleep(1.2)
    a, b = pt(x=195, y=770), pt(x=195, y=360)
    sh(f"input swipe {a[0]} {a[1]} {b[0]} {b[1]} 350")
    p.wait("__g.state!='fan'", 5)
    p.wait("!!document.querySelector('#plank.up')", 25)
    time.sleep(.5)
    tap("#plank")

    # 6. звезда летит, 12. после гадания есть кнопки
    p.js("window.__star=[];(()=>{const f=()=>{const v=__g.SKY.fly;v&&window.__star.push(v);requestAnimationFrame(f)};f()})();1")
    t = time.time()
    while state() != "sky" and time.time() - t < 50:
        if p.js("!!document.querySelector('#plank.up')"):
            tap("#plank")
        time.sleep(.4)
    p.wait("window.__star.length>0", 8)
    p.wait("!__g.SKY.fly", 12)
    s = p.js("[window.__star.length,window.__star[window.__star.length-1]]")
    check("6. звезда летит на небо", s[0] > 20, f"кадров полёта {s[0]}")
    if p.js("__g.SKY.s") == "idle":
        time.sleep(.6)
        tap("#skGo")
    p.wait("__g.state=='rest'", 12)
    time.sleep(1.2)
    r = p.js("(()=>{const e=document.querySelector('#plank2'),r=e.getBoundingClientRect(),c=getComputedStyle(e);return[c.opacity,r.top,r.bottom,innerHeight]})()")
    check("12. после гадания есть «Ещё камень» и «Новый вопрос»", r[0] == "1" and r[2] <= r[3] + 1, str(r))

    # 7, 8, 9. небо
    tap("#skyB")
    p.wait("__g.SKY.s=='idle'", 8)
    time.sleep(.5)
    cam = lambda: p.js("__g.SKY.cam")
    c0 = cam()
    swipe(100, 260, 300, 420, 450)
    c1 = cam()
    check("9. небо вертится пальцем", abs(c0[0] - c1[0]) + abs(c0[1] - c1[1]) > 3, f"{c0} → {c1}")
    time.sleep(.8)
    swipe(300, 715, 110, 715, 400)
    p.wait("__g.SKY.s=='idle'", 5)
    m = cam()[2]
    check("7. месяцы листаются", m != c1[2], f"{c1[2]} → {m}")
    sh("input keyevent 3")
    time.sleep(2.5)
    sh(f"am start -n {PKG}/.MainActivity")
    time.sleep(4)
    check("8. после сворачивания небо на том же месяце", p.js("__g.SKY.o") == 1 and cam()[2] == m, f"{m} → {cam()[2]}")
    tap("#skGo")
    p.wait("__g.SKY.s=='home'", 6)
    time.sleep(.5)

    # 3. альбом: вкладки сразу, прокрутка есть
    tap("#alb")
    time.sleep(.9)
    for t_ in ("backs", "hist", "cards"):
        p.js("window.__tb=0;(()=>{const f=()=>{const q=document.querySelector('.pn:not([hidden])');q&&q.dataset.p=='%s'&&q.firstChild?window.__tb=performance.now():requestAnimationFrame(f)};f()})();1" % t_)
        tap(f"[data-a={t_}]")
        p.wait("window.__tb>0", 6)
        d = p.js("window.__tb-window.__td")
        check(f"3. вкладка «{t_}» открывается сразу", d < 250, f"{d:.0f} мс")
        time.sleep(.5)
    # с 24.12.2026 на вкладке полка колод, карты — внутри колоды
    if p.js("!!document.querySelector('[data-dk]')"):
        tap("[data-dk]")
        time.sleep(1.2)
    y0 = p.js("document.getElementById('album').scrollTop")
    swipe(195, 700, 195, 260, 300)
    time.sleep(.5)
    y1 = p.js("document.getElementById('album').scrollTop")
    check("3. страница альбома листается", y1 > y0 + 60, f"{y0} → {y1:.0f}")
    sh("input keyevent 4")
    time.sleep(1)
    check("5. «Назад» возвращает к колодам", p.js("!!document.querySelector('[data-dk]')"))
    sh("input keyevent 4")
    time.sleep(.8)
    check("5. «Назад» закрывает альбом", not p.js("document.getElementById('album').classList.contains('up')"))

    print(f"самая долгая задержка касания: {p.js('Math.round(window.__lag)')} мс; ошибки страницы: {p.errors[:3]}")
    # 5. со стола — одним нажатием с экрана
    sh("input keyevent 4")
    time.sleep(1.5)
    # страница остаётся наготове под приложением: спит и сняла стол с экрана
    gone = p.js("document.getElementById('st').classList.contains('zz')&&document.getElementById('seg').dataset.t=='chest'")
    check("5. со стола выходим одним нажатием", gone)
    # 13. жест «Назад» от края: у него свой путь, клавиша его не проверяет (25.12.2026)
    if sh("settings get secure navigation_mode").strip() == "2":
        edge = f"input swipe 2 {h // 2} {int(w * .4)} {h // 2 + 20} 140"
        sh(f"am start -n {PKG}/.MainActivity -a android.intent.action.VIEW -d loveapp://open/fortune")
        time.sleep(4)
        was = p.js("document.getElementById('st').classList.contains('zz')")
        sh(edge)
        time.sleep(1.5)
        check("13. жест «Назад» уводит со стола", not was and p.js("document.getElementById('st').classList.contains('zz')"))
    else:
        print("– 13. жест «Назад» не проверен: на устройстве кнопки, а не жесты")
    print("ИТОГ:", "всё прошло" if not bad else "НЕ ПРОШЛО: " + "; ".join(bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())

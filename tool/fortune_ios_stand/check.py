#!/usr/bin/env python3
"""Гадание на iPhone настоящим касанием: python3 check.py <udid> <папка снимков>

Стенд (main.dart) отвечает по http://127.0.0.1:8799, касания делает тест Apple из
touch/ по командам в /tmp/tgtouch. Главный вопрос — доходят ли касания до страницы
после рекламы, шторки и сворачивания: комната просмотра в таком же встроенном
браузере теряла их у трети людей."""
import json, os, subprocess, sys, time, urllib.request

U, OUT = sys.argv[1], sys.argv[2]
D = "/tmp/tgtouch/"
bad, n, shots = [], 0, 0
START, LIMIT = time.time(), 24 * 60  # машины GitHub медленные, но вечно не ждём


def call(path, body=""):
    r = json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:8799" + path, data=body.encode()), timeout=40))
    if "error" in r:
        raise RuntimeError(r["error"])
    return r["v"]


js = lambda c: call("/js", c)
st = lambda: js("__g.state")


def hand(*a):
    global n
    with open(f"{D}{n}.tmp", "w") as f:
        f.write(" ".join(map(str, a)) + "\n")
    os.rename(f"{D}{n}.tmp", f"{D}{n}.cmd")
    t = time.time()
    while not os.path.exists(f"{D}{n}.done"):
        if time.time() - t > 60:
            raise TimeoutError(f"рука не ответила: {a}")
        time.sleep(.01)
    n += 1


def step(name):
    print(f"— {name}, {time.time() - START:.0f} с", flush=True)
    if time.time() - START > LIMIT:
        raise TimeoutError("вышло время прогона")


def shot(name):
    global shots
    shots += 1
    subprocess.run(["xcrun", "simctl", "io", U, "screenshot", f"{OUT}/{shots:02d}-{name}.png"], capture_output=True)


def check(name, ok, detail=""):
    print(("✓ " if ok else "✗ ") + name + (f" — {detail}" if detail != "" else ""), flush=True)
    if not ok:
        bad.append(name)
        shot("НЕ-ПРОШЛО")
    return ok


def wait(code, sec=20, f=js):
    t = time.time()
    while not f(code):
        if time.time() - t > sec:
            raise TimeoutError(code)
        time.sleep(.05)
    return time.time() - t


def pt(sel=None, x=0, y=0):
    if sel:
        return js(f"(()=>{{const r=document.querySelector({json.dumps(sel)}).getBoundingClientRect();return[r.x+r.width/2,r.y+r.height/2]}})()")
    return js(f"(()=>{{const r=document.getElementById('st').getBoundingClientRect();return[r.x+{x}/390*r.width,r.y+{y}/844*r.height]}})()")


def tap(sel=None, **at):
    hand("tap", *pt(sel, **at))


def drag(x0, y0, x1, y1, v=700):
    hand("drag", *pt(x=x0, y=y0), *pt(x=x1, y=y1), v)


def alive(name, tries=1):
    """Палец на пустом месте стола: страница обязана его увидеть."""
    js("window.__pd=0;window.__pdOn||(window.__pdOn=1,addEventListener('pointerdown',()=>window.__pd++,true));1")
    for _ in range(tries):
        tap(x=30, y=420)
        time.sleep(.25)
    got = js("window.__pd")
    return check(f"касание доходит: {name}", got >= tries, f"{got} из {tries}")


def table(sec=60):
    """С экрана сундука к столу нажатием на вкладку. Вернёт секунды до показа."""
    t = time.time()
    while not (call("/state") or {}).get("ready"):
        if time.time() - t > sec:
            raise TimeoutError("страница не загрузилась: " + str(call("/state")))
        time.sleep(.1)
    ready = time.time() - t
    time.sleep(1.2)
    w = js("innerWidth")
    hand("tap", w * .635, call("/state")["top"] + 28)
    t = time.time()
    while not call("/state")["shown"]:
        if time.time() - t > 12:
            check("вкладка «Гадание» открывает стол", False, str(call("/state")))
            raise TimeoutError("стол не показался")
        time.sleep(.05)
    shown = time.time() - t
    wait("['ask','rest'].includes(__g.state)", 15)
    time.sleep(.8)
    return ready, shown


def cards(first):
    """Смешать (первый камень), вытянуть карту, дождаться стола."""
    if first:
        wait("__g.state=='mix'", 12)
        time.sleep(.4)
        a = js("[...document.querySelectorAll('.slab')].map(e=>e.style.transform).join()")
        drag(90, 640, 300, 740)
        check("карты мешаются пальцем", a != js("[...document.querySelectorAll('.slab')].map(e=>e.style.transform).join()"))
        for _ in range(6):
            if st() != "mix":
                break
            drag(300, 640, 90, 740)
    wait("__g.state=='fan'", 15)
    time.sleep(1.2)
    if first:
        a = js("document.querySelector(\"#fan [data-j='0']\").style.transform")
        drag(300, 775, 150, 775, 500)
        check("веер листается", a != js("document.querySelector(\"#fan [data-j='0']\").style.transform") and st() == "fan", st())
        time.sleep(1)
        shot("веер")
        drag(195, 770, 195, 360, 900)
        time.sleep(.6)
        if not check("карта тянется к шару", st() != "fan", st()):
            tap("#fan [data-j='0']")
    else:
        tap("#fan [data-j='0']")
    wait("!!document.querySelector('#plank.up')", 30)
    time.sleep(.5)
    shot("карта")
    tap("#plank")
    t = time.time()
    while st() != "rest":
        if time.time() - t > 60:
            raise TimeoutError("стол не успокоился: " + st())
        if js("!!document.querySelector('#skAct.up')"):
            time.sleep(.6)
            shot("небо")
            tap("#skGo")
        elif js("!!document.querySelector('#plank.up')"):
            tap("#plank")
        time.sleep(.4)
    time.sleep(1)


def main():
    t = time.time()
    while True:
        try:
            call("/state")
            break
        except Exception:
            if time.time() - t > 90:
                raise
            time.sleep(.5)
    call("/open")
    time.sleep(1.5)
    shot("сундук")
    ready, shown = table()
    print(f"страница готова через {ready + 1.5:.1f} с после входа, стол на экране через {shown:.2f} с после нажатия")
    shot("стол")
    js("window.__er=[];addEventListener('error',e=>__er.push(String(e.message)));addEventListener('unhandledrejection',e=>__er.push(String(e.reason)));1")
    g = js("[innerWidth,innerHeight,document.getElementById('st').getBoundingClientRect().height,devicePixelRatio,scrollY]")
    print("экран страницы", g, "отступы", call("/state")["top"], call("/state")["bottom"])
    alive("первый вход", 5)

    js("window.__rub=0;(()=>{let l=null;const f=()=>{const r=__g.ball.rub,e=r[r.length-1];if(e&&e!==l){window.__rub++;l=e}requestAnimationFrame(f)};f()})();1")
    drag(150, 290, 245, 350, 300)
    check("шар гладится", js("window.__rub") > 4, js("window.__rub"))

    step("клавиатура")
    # клавиатура
    tap("#q")
    time.sleep(1.6)
    shot("клавиатура")
    v = js("[visualViewport.height,innerHeight,scrollY,document.querySelector('#note').getBoundingClientRect().top,document.querySelector('#q').getBoundingClientRect().bottom]")
    check("поле вопроса видно над клавиатурой", v[4] > 0 and v[4] < v[0] + 1 or v[0] == v[1] and v[4] < v[1] * .6, str(v))
    hand("type", "Ping")
    time.sleep(.4)
    check("текст печатается", "ping" in js("document.querySelector('#q').value").lower(), js("document.querySelector('#q').value"))
    tap(x=30, y=130)
    time.sleep(1)
    check("страница не съехала после клавиатуры", js("scrollY") == 0 and abs(js("innerHeight") - g[1]) < 2, str(js("[scrollY,innerHeight]")))
    tap("#go")
    wait("__g.state=='stone'", 12)
    time.sleep(.8)
    shot("камни")
    tap("[data-k=love]")
    cards(True)
    shot("итог")
    r = js("(()=>{const r=document.querySelector('#plank2').getBoundingClientRect();return[r.top,r.bottom,innerHeight]})()")
    check("кнопки целиком на экране", r[1] <= r[2] + 1, str(r))

    step("второй камень")
    # второй камень бесплатно, третий за «рекламу»
    tap("#plankA")
    wait("__g.state=='stone'", 8)
    time.sleep(.8)
    check("второй камень без рекламы", call("/state")["ads"] == 0)
    tap("[data-k=day]")
    cards(False)
    tap("#plankA")
    time.sleep(1.5)
    shot("реклама")
    wait("__g.state=='stone'", 20)
    time.sleep(1)
    check("третий камень за один ролик", call("/state")["ads"] == 1)
    if alive("после рекламы", 5):
        tap("[data-k=next]")
        cards(False)
        shot("после рекламы")
    call("/sheet")
    alive("после шторки приложения", 5)
    hand("home")
    time.sleep(2)
    subprocess.run(["xcrun", "simctl", "launch", U, "com.togetherly.love"], capture_output=True)
    time.sleep(2.5)
    shot("вернулись")
    alive("после сворачивания", 5)

    step("небо и альбом")
    # небо и альбом
    if st() == "rest":
        tap("#skyB")
        wait("__g.SKY.s=='idle'", 8)
        time.sleep(.5)
        c = js("__g.SKY.cam")
        drag(100, 260, 300, 420, 500)
        check("небо вертится", c != js("__g.SKY.cam"))
        shot("небо сам")
        tap("#skGo")
        wait("__g.SKY.s=='home'", 8)
        time.sleep(.6)
        tap("#alb")
        time.sleep(1)
        shot("альбом")
        tap("[data-dk]")
        time.sleep(1.2)
        a = js("document.getElementById('album').scrollTop")
        drag(195, 700, 195, 260, 900)
        time.sleep(.6)
        check("альбом листается", js("document.getElementById('album').scrollTop") > a + 60, js("document.getElementById('album').scrollTop"))
        shot("карты колоды")
        js("TG.back()")
        time.sleep(.6)
        js("TG.back()")
        time.sleep(1)
    fps = js("(()=>{window.__f=[];let l=0;const f=(t)=>{l&&__f.push(t-l);l=t;__f.length<240&&requestAnimationFrame(f)};requestAnimationFrame(f);return 1})()") and time.sleep(6) or js("(()=>{const a=[...__f].sort((x,y)=>x-y);return[a.length,a[a.length>>1],a[Math.floor(a.length*.95)]]})()")
    print("кадры стола на симуляторе [число, середина, 95 %] мс:", fps)
    print("ошибки страницы:", js("__er.slice(0,5)"))
    check("ошибок страницы нет", not js("__er.length"))

    step("возврат")
    # со стола на сундук и обратно; потом заходы заново, каждый после рекламы
    tap("#seg [data-t=chest]")
    time.sleep(3.2)
    check("вкладка «Сундук» возвращает сундук", not call("/state")["shown"])
    shot("снова сундук")
    table()
    alive("второй раз на том же экране", 3)
    for i in range(1, 7):
        step(f"заход {i}")
        call("/pop")
        time.sleep(1.6)
        call("/sheet" if i % 2 else "/modal")
        call("/open")
        time.sleep(.6)
        try:
            table()
            alive(f"заход {i} после {'шторки' if i % 2 else 'рекламы'}", 3)
        except Exception as e:
            check(f"заход {i}", False, str(e)[:200])
    print("ИТОГ:", "всё прошло" if not bad else "НЕ ПРОШЛО: " + "; ".join(bad))


try:
    main()
except Exception as e:
    print("СТОП", type(e).__name__, str(e)[:400])
    shot("стоп")
    bad.append("стоп")
    try:
        print("состояние", call("/state"), st())
    except Exception as e2:
        print(e2)
finally:
    try:
        hand("quit")
    except Exception:
        pass
sys.exit(1 if bad else 0)

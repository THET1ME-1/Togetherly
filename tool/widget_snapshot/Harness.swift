import SwiftUI
import UIKit
import ImageIO

// Стенд снимка парного виджета на симуляторе (ios-widget-snapshot.yml).
//
// Собирается из НАСТОЯЩИХ файлов расширения (ios/TogetherlyWidget/*.swift,
// кроме бандла с @main) плюс этот файл. Кладёт в общий UserDefaults те же
// ключи, что пишет приложение, и рисует `LoveWidgetView` в PNG через
// ImageRenderer — тем же кодом SwiftUI, что рисует виджет на столе. Движения
// виджет не умеет, так что неподвижного снимка для проверки достаточно.
//
// Два случая в одном прогоне, иначе сбой стенда не отличить от сбоя фичи:
//   control.png — обычное фото (синее с белым кругом);
//   live.png — то же фото плюс раскадровка живого фото: на моей половине
//              обязан стоять первый кадр (красный), а не синее фото.
// Итог печатается строками «ИТОГ: …», код выхода 0 только если оба верны.


/// Строка отчёта: в консоль и в файл. Консоль симулятора теряет хвост, когда
/// программа выходит сразу после печати (22.12.2026: пропали итоги закрытого
/// замка), поэтому решает файл.
func say(_ line: String) {
    print(line)
    let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("result.log")
    let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    try? (old + line + "\n").write(to: url, atomically: true, encoding: .utf8)
}

@main
struct SnapshotHarness: App {
    init() {
        Task { @MainActor in Self.run() }
    }

    var body: some Scene {
        WindowGroup { Color.white }
    }

    static func fixture(_ name: String) -> String {
        Bundle.main.bundlePath + "/fixtures/" + name
    }

    static func reset() {
        guard let d = AppGroup.defaults else { return }
        for k in d.dictionaryRepresentation().keys { d.removeObject(forKey: k) }
    }

    static func base() {
        let d = AppGroup.defaults
        d?.set("g1", forKey: "love_widget_group_id")
        d?.set("Аня", forKey: "my_name")
        d?.set("Боря", forKey: "partner_name")
        d?.set("Скучаю", forKey: "my_status")
        d?.set(fixture("photo.jpg"), forKey: "my_photo_path")
    }

    @MainActor
    static func render(_ name: String) -> UIImage? {
        let view = LoveWidgetView()
            .frame(width: 364, height: 170)
            .background(Color(white: 0.92))
        let r = ImageRenderer(content: view)
        r.scale = 3
        guard let img = r.uiImage, let png = img.pngData() else {
            say("ИТОГ: \(name) — ImageRenderer не дал картинку")
            return nil
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? png.write(to: docs.appendingPathComponent("\(name).png"))
        say("записан \(name).png \(Int(img.size.width))×\(Int(img.size.height))")
        return img
    }

    /// Цвет точки картинки (x, y в долях ширины и высоты).
    static func color(_ img: UIImage, _ fx: CGFloat, _ fy: CGFloat) -> (Int, Int, Int)? {
        guard let cg = img.cgImage else { return nil }
        let x = Int(CGFloat(cg.width) * fx), y = Int(CGFloat(cg.height) * fy)
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (Int(px[0]), Int(px[1]), Int(px[2]))
    }

    /// Замок платных виджетов: по каждому решению приложения рисуем содержимое
    /// (зелёное) и смотрим, осталось ли оно или встала заставка.
    @MainActor
    static func locks() -> Bool {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let cases: [(String, String?, String, Bool)] = [
            ("lock_none", nil, "", false),
            ("lock_open", "open", "", false),
            ("lock_trial", "trial", "\(now + 600_000)", false),
            ("lock_trial_over", "trial", "\(now - 1)", true),
            ("lock_closed", "locked", "", true),
        ]
        var ok = true
        for (name, gate, until, closed) in cases {
            reset()
            if let gate { AppGroup.defaults?.set(gate, forKey: "plus_gate") }
            AppGroup.defaults?.set(until, forKey: "plus_gate_until")
            let view = Color.green.plusLocked("lock_note", "Заметка").frame(width: 170, height: 170)
            let p = ImageRenderer(content: view).uiImage.flatMap { color($0, 0.04, 0.04) }
            let shown = p.map { $0.1 > 150 && $0.0 < 110 && $0.2 < 130 } ?? false
            let right = shown != closed
            say("ИТОГ: \(name) — \(shown ? "содержимое" : "заставка") \(right ? "верно" : "НЕВЕРНО") \(String(describing: p))")
            ok = ok && right
        }
        // Снимки для глаз: три размера, светлая тема «Новый год» и цвета по умолчанию
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let sizes: [(String, CGFloat, CGFloat, String)] = [("small", 170, 170, "Заметка"), ("medium", 364, 170, "Календарь лет"), ("long", 158, 158, "Настроение в одно касание")]
        for theme in ["base", "newyear"] {
            reset()
            if theme == "newyear" {
                for (k, v) in ["primary": "#D8413B", "onPrimary": "#FFFFFF", "primaryContainer": "#FFDAD6", "onPrimaryContainer": "#410002"] {
                    AppGroup.defaults?.set(v, forKey: "wtheme_\(k)")
                }
            }
            for (name, w, h, title) in sizes {
                let t = WidgetTheme()
                let view = PlusLockView(title: title).frame(width: w, height: h).background(t.primaryContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                let r = ImageRenderer(content: view)
                r.scale = 3
                try? r.uiImage?.pngData()?.write(to: docs.appendingPathComponent("lock_\(theme)_\(name).png"))
            }
        }
        return ok
    }

    /// «Карта дня»: каждое состояние рисуем и проверяем по точкам. Закрыта или
    /// открыта — по точке карты: рубашка «Карпы» синяя, карта «Луна» по краю
    /// бумажная, а вчерашняя карта обязана быть закрытой.
    @MainActor
    static func dayCard() -> Bool {
        let cal = Calendar(identifier: .gregorian), now = Date(), docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        func key(_ d: Date) -> String {
            let c = cal.dateComponents([.year, .month, .day], from: d)
            return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        }
        let plain = "#2b5a6e,#35697e,#22495a,#efc267,star", ny = "#a52f3f,#b8404c,#84222f,#efc267,snow", tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
        func fill(table: String, back: String, card: String?, day: String, line: String, deed: String, lang: Bool = false) {
            reset()
            let d = AppGroup.defaults
            d?.set("g1", forKey: "daycard_latest_group")
            if !table.isEmpty { d?.set(table, forKey: "daycard_g1_table") }
            if !back.isEmpty { d?.set(fixture("day_back_\(back).webp.jpg"), forKey: "daycard_g1_back") }
            d?.set(fixture("day_tu_wow.webp.jpg"), forKey: "daycard_tu_wow")
            d?.set(fixture("day_tu_look.webp.jpg"), forKey: "daycard_tu_look")
            if let card {
                d?.set(day, forKey: "daycard_g1_day"); d?.set(fixture("day_card_\(card).webp.jpg"), forKey: "daycard_g1_card")
                d?.set(line, forKey: "daycard_g1_line"); d?.set(deed, forKey: "daycard_g1_deed")
            }
            if lang { d?.set("Karte des Tages", forKey: "wl_dc_title"); d?.set("Eine für euch zwei", forKey: "wl_dc_one"); d?.set("Aufdecken", forKey: "wl_dc_open") }
        }
        // имя, ширина, высота, дата показа, открыта ли обязана быть, сукно
        let moon = ("Вечер будет лучше утра", "Напишите друг другу перед сном что-нибудь тёплое"), rings = ("Heute klingen Versprechen besonders ernst", "Versprecht euch eine Kleinigkeit und haltet sie bis zum Abend ein")
        let cases: [(String, CGFloat, CGFloat, Date, Bool, Bool, () -> Void)] = [
            ("day_medium_closed", 364, 170, now, false, false, { fill(table: plain, back: "b_koi", card: nil, day: "", line: "", deed: "") }),
            ("day_medium_open", 364, 170, now, true, false, { fill(table: plain, back: "b_koi", card: "ru_moon", day: key(now), line: moon.0, deed: moon.1) }),
            ("day_medium_yesterday", 364, 170, tomorrow, false, false, { fill(table: plain, back: "b_koi", card: "ru_moon", day: key(now), line: moon.0, deed: moon.1) }),
            ("day_small_closed", 170, 170, now, false, false, { fill(table: plain, back: "b_koi", card: nil, day: "", line: "", deed: "") }),
            ("day_small_open", 170, 170, now, true, true, { fill(table: ny, back: "b_ny", card: "ru_moon", day: key(now), line: moon.0, deed: moon.1) }),
            ("day_se_open_de", 291, 141, now, true, true, { fill(table: ny, back: "b_ny", card: "de_rings", day: key(now), line: rings.0, deed: rings.1) }),
            ("day_se_closed_de", 291, 141, now, false, true, { fill(table: ny, back: "b_ny", card: nil, day: "", line: "", deed: "", lang: true) }),
            ("day_ipad", 342, 342, now, false, false, { fill(table: plain, back: "b_koi", card: nil, day: "", line: "", deed: "") }),
            ("day_empty", 364, 170, now, false, false, { reset() }),
            ("day_broken", 364, 170, now, false, false, { fill(table: "мусор", back: "нет", card: "нет", day: key(now), line: "x", deed: "y") }),
        ]
        var ok = true
        for (name, w, h, date, open, red, set) in cases {
            set()
            let s = Store(), g = s.latestGroup("daycard_latest_group"), isOpen = s.string("daycard_\(g)_day") == key(date) && s.uiImage("daycard_\(g)_card") != nil
            let table = red ? Color(hex: 0xA52F3F) : Color(hex: 0x2B5A6E)
            let r = ImageRenderer(content: DayCardView(today: date).frame(width: w, height: h).background(table).clipShape(RoundedRectangle(cornerRadius: 24)))
            r.scale = 3
            guard let img = r.uiImage, let png = img.pngData() else { say("ИТОГ: \(name) — НЕ нарисовался"); ok = false; continue }
            try? png.write(to: docs.appendingPathComponent("\(name).png"))
            // золотая строчка по верхнему краю посередине: рамка на месте
            let u = (w / h > 1.45 ? min(h / 158, w / 280) : min(w, h) / 158)
            let gold = (-2...2).contains { d in color(img, 0.5, (9 * u + CGFloat(d) * 0.4) / h).map { $0.0 > 190 && $0.1 > 140 && $0.2 < 150 } ?? false }
            // карта на месте: по её площади много разных цветов, у голой тени один-два
            let cw = (w / h > 1.45 ? 93 : 86) * u, cx = w / h > 1.45 ? 24 * u + cw / 2 : w / 2
            var tones = Set<Int>()
            for i in -4...4 { for j in -5...5 {
                if let c = color(img, (cx + CGFloat(i) * cw * 0.09) / w, (h / 2 + CGFloat(j) * cw * 0.1) / h) { tones.insert((c.0 / 40) * 100 + (c.1 / 40) * 10 + c.2 / 40) }
            } }
            let card = tones.count > 6
            let right = isOpen == open && gold && card
            say("ИТОГ: \(name) — \(isOpen ? "открыта" : "закрыта"), карта \(card ? "есть" : "НЕТ") (\(tones.count)), строчка \(gold ? "есть" : "НЕТ") \(right ? "верно" : "НЕВЕРНО")")
            ok = ok && right
        }
        return ok
    }

    @MainActor
    static func run() {
        var ok = true
        ok = dayCard() && ok

        // ── обычное фото: контроль стенда ──
        reset(); base()
        let control = render("control")
        // точка моей половины в стороне от подписей и аватарки: у левого края
        let c0 = control.flatMap { color($0, 0.06, 0.6) }
        say("control: точка моей половины \(String(describing: c0))")
        let blue = c0.map { $0.2 > 120 && $0.0 < 120 } ?? false
        say("ИТОГ: control — \(blue ? "синее фото на месте" : "фото НЕ видно")")
        ok = ok && blue

        // ── живое фото: первый кадр поверх фото ──
        reset(); base()
        let manifest = (try? String(contentsOfFile: fixture("manifest.json"), encoding: .utf8)) ?? ""
        AppGroup.defaults?.set(fixture("sheet.webp"), forKey: LiveSheet.keyPath)
        AppGroup.defaults?.set(manifest, forKey: LiveSheet.keyManifest)

        let frame = LiveSheet.firstFrame(Store())
        say("первый кадр: \(frame.map { "\(Int($0.size.width))×\(Int($0.size.height))" } ?? "НЕ прочитан (WebP?)")")
        let f0 = frame.flatMap { color($0, 0.5, 0.8) }
        say("первый кадр, цвет: \(String(describing: f0))")

        let live = render("live")
        let l0 = live.flatMap { color($0, 0.06, 0.6) }
        say("live: точка моей половины \(String(describing: l0))")
        let red = l0.map { $0.0 > 150 && $0.2 < 110 } ?? false
        say("ИТОГ: live — \(red ? "первый кадр на месте" : "первого кадра НЕТ")")
        ok = ok && red && frame != nil

        ok = locks() && ok

        say("ИТОГ: \(ok ? "ВСЁ ВЕРНО" : "ЕСТЬ ОШИБКИ")")
        exit(ok ? 0 : 1)
    }
}

import SwiftUI
import WidgetKit

// MARK: - Карта дня
//
// Карта гадания, одна на двоих. Пока её сегодня не открыли, лежит рубашкой вверх,
// рядом Ту. Данные кладёт `DayCardWidgetService` (Dart): `daycard_<пара>_table` —
// цвета сукна строкой, `_back` — рубашка, `_day|_card|_line|_deed` — что открыли.
// День сверяется здесь же, полночь есть в таймлайне `RefreshProvider`: карта
// закрывается сама. Раскладка — те же числа, что в `day_card_widget.dart` и
// `DayCardPainter.kt`. Нажатие ведёт в гадание сразу к карте.

private struct DayCardTable {
    let cloth: Color, light: Color, dark: Color, stitch: Color
    let snow: Bool

    init(_ raw: String) {
        let p = raw.split(separator: ",").map(String.init)
        let c = p.prefix(4).compactMap { doingHex($0) }
        if p.count >= 5 && c.count == 4 {
            cloth = Color(hex: c[0]); light = Color(hex: c[1]); dark = Color(hex: c[2]); stitch = Color(hex: c[3])
            snow = p[4] == "snow"
        } else {
            cloth = Color(hex: 0x2B5A6E); light = Color(hex: 0x35697E); dark = Color(hex: 0x22495A); stitch = Color(hex: 0xEFC267)
            snow = false
        }
    }
}

private struct DayCardSpec {
    let size: CGSize

    var wide: Bool { size.width / size.height > 1.45 }
    var s: CGFloat { wide ? min(size.height / 158, size.width / 280) : min(size.width, size.height) / 158 }

    func card(open: Bool) -> CGRect {
        let w: CGFloat = (wide ? 93 : (open ? 92 : 86)) * s
        let h = w * 160 / 114
        let left = wide ? 24 * s : (size.width - w) / 2 - (open ? 0 : 2 * s)
        return CGRect(x: left, y: (size.height - h) / 2 - (wide || open ? 0 : 5 * s), width: w, height: h)
    }

    func tilt(open: Bool) -> Double { wide ? -3 : (open ? 0 : -2) }

    var tu: CGRect {
        let edge = size.height - (size.height - 158 * s) / 2
        return wide
            ? CGRect(x: 92 * s, y: edge - 58 * s, width: 54 * s, height: 54 * s)
            : CGRect(x: size.width / 2 + 3 * s, y: edge - 70 * s, width: 62 * s, height: 62 * s)
    }
}

/// Сукно: пятна ткани, двойная строчка со срезанными углами, звёзды или снежинки.
private struct DayCardCloth: View {
    @Environment(\.widgetRenderingMode) private var mode
    let table: DayCardTable
    let s: CGFloat

    private static let spots: [(CGFloat, CGFloat, CGFloat)] = [
        (0.12, 0.85, 30), (0.38, 0.2, 24), (0.55, 0.95, 34), (0.72, 0.3, 28), (0.86, 0.75, 38), (0.97, 0.1, 22), (0.03, 0.25, 26),
    ]

    var body: some View {
        Canvas { context, size in
            // Тонированные и прозрачные иконки: система красит всё белым, поэтому
            // пятен нет, остаётся одна строчка.
            if mode == .fullColor {
                for (i, spot) in Self.spots.enumerated() {
                    let r = spot.2 * s
                    let rect = CGRect(x: spot.0 * size.width - r, y: spot.1 * size.height - 0.8 * r, width: 2 * r, height: 1.6 * r)
                    context.fill(Path(ellipseIn: rect), with: .color((i % 2 == 1 ? table.light : table.dark).opacity(0.5)))
                }
            }
            context.stroke(frame(size, 9 * s, 13 * s), with: .color(table.stitch), style: StrokeStyle(lineWidth: 1.7 * s, lineJoin: .round))
            context.stroke(frame(size, 13.5 * s, 11 * s), with: .color(table.stitch.opacity(0.7)), style: StrokeStyle(lineWidth: 0.9 * s, lineJoin: .round))
            let q = 13 * s
            for c in [CGPoint(x: q, y: q), CGPoint(x: size.width - q, y: q), CGPoint(x: q, y: size.height - q), CGPoint(x: size.width - q, y: size.height - q)] {
                if table.snow {
                    for i in 0..<3 {
                        let a = Double(i) * .pi / 3
                        let dx = CGFloat(cos(a)) * 5.5 * s, dy = CGFloat(sin(a)) * 5.5 * s
                        var line = Path()
                        line.move(to: CGPoint(x: c.x - dx, y: c.y - dy))
                        line.addLine(to: CGPoint(x: c.x + dx, y: c.y + dy))
                        context.stroke(line, with: .color(Color(hex: 0xF7E7C4)), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
                    }
                } else {
                    var star = Path()
                    for i in 0..<8 {
                        let a = Double(i) * .pi / 4 - .pi / 2
                        let r = (i % 2 == 1 ? 1.76 : 5.5) * s
                        let p = CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r)
                        if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
                    }
                    star.closeSubpath()
                    context.fill(star, with: .color(table.stitch))
                }
            }
        }
    }

    private func frame(_ size: CGSize, _ d: CGFloat, _ cut: CGFloat) -> Path {
        let w = size.width, h = size.height
        var p = Path()
        p.move(to: CGPoint(x: d + cut, y: d))
        p.addLine(to: CGPoint(x: w - d - cut, y: d))
        p.addLine(to: CGPoint(x: w - d, y: d + cut))
        p.addLine(to: CGPoint(x: w - d, y: h - d - cut))
        p.addLine(to: CGPoint(x: w - d - cut, y: h - d))
        p.addLine(to: CGPoint(x: d + cut, y: h - d))
        p.addLine(to: CGPoint(x: d, y: h - d - cut))
        p.addLine(to: CGPoint(x: d, y: d + cut))
        p.closeSubpath()
        return p
    }
}

/// Открыт для стенда снимков (`tool/widget_snapshot`).
struct DayCardView: View {
    @Environment(\.widgetRenderingMode) private var mode
    let today: Date

    private static func key(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    var body: some View {
        let store = Store()
        let g = store.latestGroup("daycard_latest_group")
        let table = DayCardTable(store.string("daycard_\(g)_table"))
        let isToday = store.string("daycard_\(g)_day") == Self.key(today)
        let face = isToday ? store.uiImage("daycard_\(g)_card", maxSide: 480) : nil

        GeometryReader { geo in
            let spec = DayCardSpec(size: geo.size)
            let s = spec.s
            let open = face != nil
            let at = spec.card(open: open)
            let angle = Angle(degrees: spec.tilt(open: open))
            ZStack(alignment: .topLeading) {
                DayCardCloth(table: table, s: s)
                if mode == .fullColor {
                    RoundedRectangle(cornerRadius: 8 * s)
                        .fill(Color(hex: 0x12060F).opacity(0.35))
                        .frame(width: at.width, height: at.height)
                        .rotationEffect(angle)
                        .offset(x: at.minX + 6 * s, y: at.minY + 7 * s)
                }
                // Вшитая рубашка — пока приложение не скачало выбранную парой: без неё на столе лежала одна тень.
                if let picture = face ?? store.uiImage("daycard_\(g)_back", maxSide: 480) ?? UIImage(named: "day_card_back") {
                    Image(uiImage: picture)
                        .resizable()
                        .tgFullColorImage()
                        .frame(width: at.width, height: at.height)
                        .rotationEffect(angle)
                        .offset(x: at.minX, y: at.minY)
                }
                if !open, let tu = store.uiImage(spec.wide ? "daycard_tu_wow" : "daycard_tu_look", maxSide: 240) ?? UIImage(named: spec.wide ? "day_card_tu_wow" : "day_card_tu_look") {
                    Image(uiImage: tu)
                        .resizable()
                        .tgFullColorImage()
                        .frame(width: spec.tu.width, height: spec.tu.height)
                        .offset(x: spec.tu.minX, y: spec.tu.minY)
                }
                if spec.wide {
                    let left = (open ? 134 : 158) * s
                    Group {
                        if open {
                            words(line: store.string("daycard_\(g)_line"), deed: store.string("daycard_\(g)_deed"), s: s)
                        } else {
                            invite(s: s)
                        }
                    }
                    .frame(width: max(1, geo.size.width - left - 24 * s), height: max(1, geo.size.height - 36 * s), alignment: .leading)
                    .offset(x: left, y: 18 * s)
                }
            }
        }
        .tgContainerBackground(table.cloth)
        .widgetURL(URL(string: "loveapp://open/fortune?card=1"))
    }

    private func words(line: String, deed: String, s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7 * s) {
            Text(line)
                .font(.system(size: 15.5 * s, weight: .heavy, design: .rounded))
                .foregroundColor(Color(hex: 0xFFE9CC))
                .minimumScaleFactor(0.62)
                .fixedSize(horizontal: false, vertical: true)
            Text(deed)
                .font(.system(size: 13.5 * s, weight: .semibold, design: .rounded))
                .foregroundColor(Color(hex: 0xFFE0C8))
                .minimumScaleFactor(0.62)
        }
    }

    private func invite(s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7 * s) {
            Text(WidgetText.get("dc_title", "Карта дня"))
                .font(.system(size: 18 * s, weight: .black, design: .rounded))
                .foregroundColor(Color(hex: 0xFFE9CC))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text(WidgetText.get("dc_one", "Одна на вас двоих"))
                .font(.system(size: 13.5 * s, weight: .semibold, design: .rounded))
                .foregroundColor(Color(hex: 0xFFE0C8))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Text(WidgetText.get("dc_open", "Открыть"))
                .font(.system(size: 13 * s, weight: .heavy, design: .rounded))
                .foregroundColor(mode == .fullColor ? Color(hex: 0x3A1320) : .white)
                .lineLimit(1)
                .padding(.horizontal, 14 * s)
                .frame(height: 30 * s)
                .background(Capsule().fill(mode == .fullColor ? Color(hex: 0xF0CF94) : Color.white.opacity(0.22)))
                .padding(.top, 4 * s)
        }
    }
}

struct DayCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayCardWidget", provider: RefreshProvider()) { entry in
            DayCardView(today: entry.date).unredacted()
        }
        .configurationDisplayName("Карта дня")
        .description("Карта гадания на сегодня, одна на вас двоих.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

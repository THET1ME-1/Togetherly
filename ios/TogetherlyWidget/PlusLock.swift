import SwiftUI
import WidgetKit

// MARK: - Замок виджетов, которые входят в Togetherly+
//
// Каталог приложения закрывает платное сам, но поставить виджет можно и из
// галереи iPhone, мимо приложения. Поэтому решение проверяется при каждой
// отрисовке: закрыто — вместо содержимого заставка, нажатие по ней открывает
// экран Togetherly+. Ставится одной строкой `.plusLocked("lock_note", "Заметка")`.
//
// Решение кладёт приложение (`lib/services/widget_plus_gate.dart`). Нет его —
// открыто: заплативший не должен увидеть замок из-за того, что приложение после
// обновления ещё не запускали. Правило то же, что в `PlusWidgetProvider.kt`.

enum PlusLock {
    static func locked(gate: String?, until: String?, nowMs: Int64) -> Bool {
        switch gate {
        case "locked": return true
        // Неделя из сундука: срок вышел, а приложение ещё не открывали.
        case "trial": return (Int64(until ?? "") ?? Int64.max) <= nowMs
        default: return false
        }
    }

    static var isLocked: Bool {
        let s = Store()
        return locked(
            gate: s.stringOrNil("plus_gate"),
            until: s.stringOrNil("plus_gate_until"),
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }
}

struct PlusLockView: View {
    let title: String

    var body: some View {
        let t = WidgetTheme()
        VStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(t.onPrimary)
                .frame(width: 36, height: 36)
                .tgCapsule(t.primary)
            Text(title)
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(t.onPrimaryContainer)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text("Togetherly+")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(t.onPrimary)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .tgCapsule(t.primary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tgContainerBackground(t.primaryContainer)
        .widgetURL(URL(string: "loveapp://open/plus"))
    }
}

private struct PlusLocked: ViewModifier {
    let title: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if PlusLock.isLocked {
            PlusLockView(title: title).unredacted()
        } else {
            content
        }
    }
}

extension View {
    /// Содержимое — только с Togetherly+, иначе заставка с названием виджета.
    func plusLocked(_ key: String, _ ru: String) -> some View {
        modifier(PlusLocked(title: WidgetText.get(key, ru)))
    }
}

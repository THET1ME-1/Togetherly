"""Есть ли в iOS SDK всё, к чему обращается бинарь из SwiftUI и WidgetKit.

Вход: вывод `nm -um <бинарь>` и путь к SDK (например iPhoneOS18.5.sdk).
Список экспортов фреймворков берётся из их .tbd. Символ, которого в SDK нет:
сильный — бинарь не загрузится вовсе, слабый — на его месте пустота, и
обращение к нему (тип в описании вьюхи, вызов) роняет расширение.
"""
import re
import sys
from pathlib import Path

nm_text = Path(sys.argv[1]).read_text()
sdk = Path(sys.argv[2])

# Фреймворки, чьи символы сверяем, и .tbd, где их искать (SwiftUI с iOS 18
# переносит часть символов в SwiftUICore и реэкспортирует их).
groups = {
    "SwiftUI": ["SwiftUI", "SwiftUICore"],
    "SwiftUICore": ["SwiftUI", "SwiftUICore"],
    "WidgetKit": ["WidgetKit"],
}

exported = {}
for libs in groups.values():
    for lib in libs:
        if lib in exported:
            continue
        found = set()
        for tbd in sdk.glob(f"System/Library/Frameworks/{lib}.framework/**/*.tbd"):
            found |= set(re.findall(r"_[A-Za-z0-9_$.]+", tbd.read_text(errors="ignore")))
        exported[lib] = found
        print(f"{lib}: {len(found)} символов в SDK")

missing_strong, missing_weak = [], []
for line in nm_text.splitlines():
    m = re.search(r"(weak )?external (\S+) \(from (\w+)\)", line)
    if not m or m.group(3) not in groups:
        continue
    symbol = m.group(2)
    if any(symbol in exported[lib] for lib in groups[m.group(3)]):
        continue
    (missing_weak if m.group(1) else missing_strong).append(f"{symbol} ({m.group(3)})")

for title, items in (("НЕТ в SDK, сильные", missing_strong), ("НЕТ в SDK, слабые", missing_weak)):
    print(f"{title}: {len(items)}")
    for item in items:
        print("   ", item)

sys.exit(1 if missing_strong or missing_weak else 0)

import XCTest

// Рука стенда: ждёт команды check.py в папке /tmp/tgtouch и делает настоящие
// касания. Касаемся через экран «Домой» (springboard): своему приложению тест
// перед каждым касанием ждал бы покоя, а стол гадания живой всегда.
final class Touch: XCTestCase {
  func testHand() throws {
    continueAfterFailure = true
    let dir = "/tmp/tgtouch/", fm = FileManager.default
    let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let app = XCUIApplication(bundleIdentifier: "com.togetherly.love")
    fm.createFile(atPath: dir + "alive", contents: nil)
    let end = Date().addingTimeInterval(1500)
    var n = 0
    while Date() < end {
      guard let s = try? String(contentsOfFile: dir + "\(n).cmd", encoding: .utf8), s.hasSuffix("\n") else { usleep(20_000); continue }
      let a = s.split(separator: " ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      func pt(_ i: Int) -> XCUICoordinate {
        sb.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: Double(a[i])!, dy: Double(a[i + 1])!))
      }
      switch a[0] {
      case "tap": pt(1).tap()
      case "drag": pt(1).press(forDuration: 0.02, thenDragTo: pt(3), withVelocity: XCUIGestureVelocity(rawValue: CGFloat(Double(a[5])!)), thenHoldForDuration: 0)
      case "home": XCUIDevice.shared.press(.home)
      case "type": app.typeText(a.dropFirst().joined(separator: " "))
      case "quit": fm.createFile(atPath: dir + "\(n).done", contents: nil); return
      default: XCTFail("команда \(a[0])")
      }
      fm.createFile(atPath: dir + "\(n).done", contents: nil)
      n += 1
    }
  }
}

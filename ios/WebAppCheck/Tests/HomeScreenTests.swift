import XCTest

/// Adds the web app to the home screen like a person would, then taps the
/// bottom button at several heights.
final class HomeScreenTests: XCTestCase {
  let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
  let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")

  func testBefore() { run(port: 8124, tag: "before") }
  func testAfter() { run(port: 8123, tag: "after") }

  func shot(_ name: String) {
    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  func dump(_ app: XCUIApplication, _ name: String) {
    let a = XCTAttachment(string: app.debugDescription)
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  func tapFirst(_ app: XCUIApplication, _ labels: [String], wait: TimeInterval = 8) -> Bool {
    let end = Date().addingTimeInterval(wait)
    repeat {
      for l in labels {
        let q = app.descendants(matching: .any).matching(NSPredicate(format: "(label ==[c] %@ OR identifier == %@) AND elementType IN {9, 75, 48, 40}", l, l))
        for i in 0..<min(q.count, 4) where q.element(boundBy: i).isHittable {
          q.element(boundBy: i).tap()
          return true
        }
      }
      usleep(400_000)
    } while Date() < end
    return false
  }

  func run(port: Int, tag: String) {
    continueAfterFailure = true
    safari.launch()
    sleep(3)
    _ = tapFirst(safari, ["Continue", "Not Now", "Close"], wait: 3)
    safari.open(URL(string: "http://localhost:\(port)/")!)
    sleep(25)
    shot("\(tag)-0-safari")
    if !tapFirst(safari, ["Share", "ShareButton"], wait: 3) {
      _ = tapFirst(safari, ["More", "MoreButton", "MoreMenuButton", "Page Menu"])
      sleep(1)
      if !tapFirst(safari, ["Share", "ShareButton"]) { dump(safari, "\(tag)-tree-share") }
    }
    sleep(3)
    if !tapFirst(safari, ["Add to Home Screen"], wait: 3) {
      safari.swipeUp()
      sleep(1)
      if !tapFirst(safari, ["Add to Home Screen"], wait: 4) {
        _ = tapFirst(safari, ["View More", "More"], wait: 2)
        safari.swipeUp()
        if !tapFirst(safari, ["Add to Home Screen"]) { shot("\(tag)-share-fail"); dump(safari, "\(tag)-tree-add") }
      }
    }
    sleep(3)
    shot("\(tag)-1-add")
    if !tapFirst(safari, ["Add"]) { dump(safari, "\(tag)-tree-confirm") }
    sleep(4)
    XCUIDevice.shared.press(.home)
    sleep(2)
    let icon = board.icons["Gym\(tag)"]
    for _ in 0..<3 where !icon.isHittable { board.swipeLeft(); sleep(1) }
    guard icon.exists else { shot("\(tag)-no-icon"); dump(board, "\(tag)-tree-board"); return XCTFail("no icon") }
    icon.tap()
    sleep(25)
    shot("\(tag)-2-open")
    let size = board.frame.size
    // The Next button is about 52 pt high; from its bottom edge up to its top.
    for (i, y) in [70.0, 82, 94, 106, 118].enumerated() {
      board.coordinate(withNormalizedOffset: .zero)
        .withOffset(CGVector(dx: size.width / 2, dy: size.height - y)).tap()
      sleep(3)
      shot("\(tag)-3-tap\(i)-\(Int(y))-from-bottom")
    }
  }
}

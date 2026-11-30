import AppKit
import Testing

@testable import CodexUsageMenuBar

struct CatDesktopDragTests {
  @Test func alignmentCompletesWhileThePointerIsStill() {
    let pointer = NSPoint(x: 380, y: 280)
    var drag = CatDesktopDrag(offset: NSPoint(x: 40, y: 30), grabOffset: NSPoint(x: 100, y: 120), startedAt: 0)

    #expect(drag.origin(at: pointer) == NSPoint(x: 340, y: 250))
    drag.align(at: 0.09)
    #expect(drag.origin(at: pointer) == NSPoint(x: 310, y: 205))
    #expect(drag.isAligning)

    drag.align(at: 0.18)
    #expect(drag.origin(at: pointer) == NSPoint(x: 280, y: 160))
    #expect(!drag.isAligning)
  }

  @Test func releasingMidAlignmentUsesTheLastDisplayedOffset() {
    let pointer = NSPoint(x: 380, y: 280)
    var drag = CatDesktopDrag(offset: NSPoint(x: 40, y: 30), grabOffset: NSPoint(x: 100, y: 120), startedAt: 0)
    drag.align(at: 0.09)

    let mouseUp = NSPoint(x: 382, y: 281)
    let lastDisplayed = drag.origin(at: pointer)
    let dropped = drag.origin(at: mouseUp)
    #expect(dropped == NSPoint(x: lastDisplayed.x + 2, y: lastDisplayed.y + 1))

    drag.align(at: 0.18)
    #expect(dropped != drag.origin(at: mouseUp))
  }
}

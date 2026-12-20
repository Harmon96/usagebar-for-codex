import AppKit
import Testing

@testable import CodexUsageMenuBar

struct CatDesktopDragTests {
  @Test func alignmentCompletesWhileThePointerIsStill() {
    let pointer = NSPoint(x: 380, y: 280)
    var drag = CatDesktopDrag(
      offset: NSPoint(x: 40, y: 30), panelWidth: 200, spriteSize: 160, grabPoint: CGPoint(x: 0.5, y: 0.25),
      startedAt: 0, currentFacingRight: false)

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
    var drag = CatDesktopDrag(
      offset: NSPoint(x: 40, y: 30), panelWidth: 200, spriteSize: 160, grabPoint: CGPoint(x: 0.5, y: 0.25),
      startedAt: 0, currentFacingRight: false)
    drag.align(at: 0.09)

    let mouseUp = NSPoint(x: 382, y: 281)
    let lastDisplayed = drag.origin(at: pointer)
    let dropped = drag.origin(at: mouseUp)
    #expect(dropped == NSPoint(x: lastDisplayed.x + 2, y: lastDisplayed.y + 1))

    drag.align(at: 0.18)
    #expect(dropped != drag.origin(at: mouseUp))
  }

  @Test @MainActor func takingHoldOnEitherSideMirrorsTheCatAndItsGrip() {
    let pointer = NSPoint(x: 380, y: 280)
    let grabPoint = CatArt.carriedGrabPoint
    for (mouseX, facesRight, alignedX): (CGFloat, Bool, CGFloat) in [(80, false, 286), (120, true, 274)] {
      var drag = CatDesktopDrag(
        offset: NSPoint(x: mouseX, y: 30), panelWidth: 200, spriteSize: 96, grabPoint: grabPoint,
        startedAt: 0, currentFacingRight: !facesRight)
      drag.align(at: 0.18)
      #expect(drag.origin(at: pointer) == NSPoint(x: alignedX, y: 204))
      #expect(CatDesktopSprite(pose: .carried, facingRight: drag.facingRight).mirrorsArtwork == facesRight)
    }
  }

  @Test func centeredGrabsKeepTheCurrentDirectionAndBoxesKeepTheOriginalGrip() {
    let offset = NSPoint(x: 100, y: 30)
    let centered = CatDesktopDrag(
      offset: offset, panelWidth: 200, spriteSize: 96, grabPoint: CGPoint(x: 0.4, y: 0.25),
      startedAt: 0, currentFacingRight: true)
    #expect(centered.facingRight)

    let box = CatDesktopDrag(
      offset: NSPoint(x: 80, y: 30), panelWidth: 200, spriteSize: 96, grabPoint: nil, startedAt: 0,
      currentFacingRight: true)
    #expect(!box.isAligning)
    #expect(box.origin(at: NSPoint(x: 380, y: 280)) == NSPoint(x: 300, y: 250))
  }
}

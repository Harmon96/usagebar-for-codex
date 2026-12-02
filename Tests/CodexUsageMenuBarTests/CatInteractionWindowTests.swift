import AppKit
import SwiftUI
import Testing

@testable import CodexUsageMenuBar

@MainActor
struct CatInteractionWindowTests {
  @Test func firstLaunchHeaderOpensSetupAndHomeCardOpensTheCatalogSearch() async {
    // Closing the last AppKit panel can end a headless process. Only the final UI assertion earns this exit code.
    await #expect(processExitsWith: .exitCode(42)) {
      try await MainActor.run {
        try CatInteractionWindowTests().verifyHomeControls()
        exit(42)
      }
    }
  }

  private final class Layout {
    var frames: [CatCollectionControl: CGRect] = [:]
  }

  private func verifyHomeControls() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = CatCollectionStore(directory: folder) { _, _, _, _ in CatUsageBatch(samples: [], status: nil) }
    store.startOnFirstLaunch()
    try #require(store.enabled && store.state.phase == .box)
    var setupOpens = 0
    let layout = Layout()
    let view = CatCollectionShell(
      store: store, usage: AnyView(EmptyView()), onToggleDesktop: {}, onOpenSetup: { setupOpens += 1 }
    )
    .overlayPreferenceValue(CatCollectionControlBounds.self) { anchors in
      GeometryReader { proxy in
        Color.clear.onChange(of: anchors.mapValues { proxy[$0] }, initial: true) { _, frames in
          layout.frames = frames
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    _ = NSApplication.shared
    let host = NSHostingView(rootView: view)
    let rightEdge = NSScreen.screens.map(\.frame.maxX).max() ?? 0
    let panel = NSPanel(
      contentRect: NSRect(origin: CGPoint(x: rightEdge + 100, y: 0), size: host.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.orderBack(nil)
    defer {
      panel.orderOut(nil)
      panel.contentView = nil
    }

    try press(.setupHelp, layout: layout, in: host, panel: panel) { setupOpens == 1 }
    try #require(setupOpens == 1, "도구 연결 안내 opened \(setupOpens) times")
    func hasCatalogSearch() -> Bool {
      descendants(of: host).compactMap { $0 as? NSTextField }
        .contains { $0.isEditable && $0.placeholderString == "품종 또는 이름 검색" }
    }
    try press(.openCatalog, layout: layout, in: host, panel: panel, didPress: hasCatalogSearch)
    try #require(hasCatalogSearch())
  }

  private func descendants(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
  }

  private func until(_ condition: () -> Bool, host: NSView) -> Bool {
    let deadline = Date().addingTimeInterval(2)
    repeat {
      host.layoutSubtreeIfNeeded()
      if condition() { return true }
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    } while Date() < deadline
    return condition()
  }

  private func press(
    _ control: CatCollectionControl, layout: Layout, in host: NSView, panel: NSPanel, didPress: () -> Bool
  ) throws {
    try #require(until({ layout.frames[control]?.isEmpty == false }, host: host), "No layout for \(control)")
    func windowBounds() throws -> CGRect {
      var frame = try #require(layout.frames[control])
      if !host.isFlipped { frame.origin.y = host.bounds.height - frame.maxY }
      return host.convert(frame, to: nil)
    }
    if control == .openCatalog,
      let scroll = descendants(of: host).compactMap({ $0 as? NSScrollView }).first, let document = scroll.documentView
    {
      document.scrollToVisible(document.convert(try windowBounds(), from: nil))
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
      host.layoutSubtreeIfNeeded()
    }
    let bounds = try windowBounds()
    let point = NSPoint(x: bounds.midX, y: bounds.midY)
    let target = descendants(of: host).compactMap { $0 as? NSButton }.first {
      !$0.isHiddenOrHasHiddenAncestor && $0.convert($0.bounds, to: nil).contains(point)
    }
    if let target {
      // This is the AppKit control backing the measured SwiftUI button, even when the panel is not key.
      target.performClick(nil)
      if until(didPress, host: host) { return }
    }
    try click(at: point, in: panel)
    if until(didPress, host: host) { return }
    let hit = host.superview.flatMap { host.hitTest($0.convert(point, from: nil)) }
    let summary =
      "\(control) window bounds \(bounds), native button \(String(describing: target)), hit \(String(describing: hit)), panel \(panel.frame)"
    if let directory = ProcessInfo.processInfo.environment["USAGEBAR_TEST_ARTIFACTS"] {
      let artifacts = URL(fileURLWithPath: directory, isDirectory: true)
      try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
      try summary.write(
        to: artifacts.appending(path: "collection-window-failure.txt"), atomically: true, encoding: .utf8)
    }
    try #require(didPress(), "\(summary)")
  }

  private func click(at location: NSPoint, in panel: NSPanel) throws {
    func event(_ type: NSEvent.EventType) throws -> NSEvent {
      try #require(
        NSEvent.mouseEvent(
          with: type, location: location, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
    }
    let up = try event(.leftMouseUp)
    // AppKit button tracking reads the matching release from this process's event queue.
    NSApplication.shared.postEvent(up, atStart: true)
    panel.sendEvent(try event(.leftMouseDown))
    panel.sendEvent(up)
  }
}

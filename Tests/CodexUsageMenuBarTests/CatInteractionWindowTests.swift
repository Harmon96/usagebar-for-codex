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

  private func verifyHomeControls() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = CatCollectionStore(directory: folder) { _, _, _, _ in CatUsageBatch(samples: [], status: nil) }
    store.startOnFirstLaunch()
    try #require(store.enabled && store.state.phase == .box)
    var setupOpens = 0
    let view = CatCollectionShell(
      store: store, usage: AnyView(EmptyView()), onToggleDesktop: {}, onOpenSetup: { setupOpens += 1 })
    _ = NSApplication.shared
    let host = NSHostingView(rootView: view)
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: host.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.alphaValue = 0
    panel.contentView = host
    panel.orderBack(nil)
    defer {
      panel.orderOut(nil)
      panel.contentView = nil
    }
    host.layoutSubtreeIfNeeded()

    let controls = descendants(of: host)
    let scroll = try #require(controls.compactMap { $0 as? NSScrollView }.first)
    let buttons = controls.compactMap { $0 as? NSButton }
    let header = buttons.filter { !$0.isDescendant(of: scroll) }
    let top = try #require(header.max { frame($0).maxY < frame($1).maxY })
    // The header lays out help before refresh; find their actual row regardless of backing scale.
    let help = try #require(
      header.filter { frame($0).minY <= frame(top).midY && frame($0).maxY >= frame(top).midY }
        .min { frame($0).minX < frame($1).minX })
    try click(help, in: panel)
    try #require(setupOpens == 1)

    // On a fresh home screen the catalog card is last, below the tracking help.
    let catalog = try #require(buttons.filter { $0.isDescendant(of: scroll) }.min { frame($0).midY < frame($1).midY })
    try click(catalog, in: panel)
    host.layoutSubtreeIfNeeded()
    let fields = descendants(of: host).compactMap { $0 as? NSTextField }
    try #require(fields.contains { $0.isEditable && $0.placeholderString == "품종 또는 이름 검색" })
  }

  private func descendants(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
  }

  private func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }

  private func click(_ button: NSButton, in panel: NSPanel) throws {
    let bounds = frame(button)
    let location = NSPoint(x: bounds.midX, y: bounds.midY)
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
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
  }
}

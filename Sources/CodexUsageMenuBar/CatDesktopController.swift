import AppKit
import Combine
import SwiftUI

private enum CatAgentState: String {
  case working
  case waiting
  case done
  case idle

  var text: String {
    switch self {
    case .working: "작업 중"
    case .waiting: "입력 기다리는 중"
    case .done: "작업 완료"
    case .idle: ""
    }
  }
}

private struct CatAgentActivity {
  let state: CatAgentState
  let text: String
  let updatedAt: Date
}

private final class CatDesktopPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

private final class CatDesktopHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct CatDesktopSprite: Equatable {
  var pose: CatDesktopPose = .idle
  var frame = 0
  var facingRight = false

  var mirrorsArtwork: Bool { facingRight && pose != .carried }
}

struct CatDesktopDrag {
  let startedAt: TimeInterval
  private let initialOffset: NSPoint
  private let grabOffset: NSPoint
  private var offset: NSPoint

  init(offset: NSPoint, grabOffset: NSPoint?, startedAt: TimeInterval) {
    self.startedAt = startedAt
    initialOffset = offset
    self.grabOffset = grabOffset ?? offset
    self.offset = offset
  }

  var isAligning: Bool { offset != grabOffset }

  mutating func align(at uptime: TimeInterval) {
    guard isAligning else { return }
    let fraction = CGFloat(min(1, max(0, (uptime - startedAt) / 0.18)))
    offset =
      fraction == 1
      ? grabOffset
      : NSPoint(
        x: initialOffset.x + (grabOffset.x - initialOffset.x) * fraction,
        y: initialOffset.y + (grabOffset.y - initialOffset.y) * fraction
      )
  }

  func origin(at pointer: NSPoint) -> NSPoint {
    NSPoint(x: pointer.x - offset.x, y: pointer.y - offset.y)
  }
}

private enum CatDesktopProp: Equatable {
  case butterfly(Int)
  case ball
}

@MainActor
final class CatDesktopController: NSObject, ObservableObject {
  static let visibilityPreferenceKey = "cat.desktop.visible"

  private let store: CatCollectionStore
  private let onOpen: () -> Void
  private let preferences: UserDefaults
  private var panel: NSPanel?
  private var propPanel: NSPanel?
  private var renderedProp: CatDesktopProp?
  private var motion = CatDesktopMotion()
  private var random = SystemRandomNumberGenerator()
  private var motionTimer: Timer?
  private var motionTimerTracksDrag = false
  private var lastTick = ProcessInfo.processInfo.systemUptime
  private var drag: CatDesktopDrag?
  private var pettingStartedAt: TimeInterval?
  private var activities: [String: CatAgentActivity] = [:]
  private var expirationTasks: [String: Task<Void, Never>] = [:]

  @Published private(set) var size: CGFloat
  @Published private(set) var lowPower: Bool
  @Published private(set) var roaming: Bool
  @Published private(set) var sprite = CatDesktopSprite()
  @Published private(set) var activityText: String?

  var wantsVisible: Bool { preferences.bool(forKey: Self.visibilityPreferenceKey) }
  var displayedCat: CatPet? { store.desktopCat }

  var displayedCatIsAdult: Bool {
    if store.displayedCat != nil { return store.displayedCatIsAdult }
    return displayedCat?.isAdult == true
  }

  init(store: CatCollectionStore, preferences: UserDefaults = .standard, onOpen: @escaping () -> Void) {
    self.store = store
    self.onOpen = onOpen
    self.preferences = preferences
    let savedSize = preferences.double(forKey: "cat.desktop.size")
    size = savedSize == 128 || savedSize == 160 ? savedSize : 96
    lowPower = preferences.bool(forKey: "cat.desktop.lowPower")
    roaming = preferences.object(forKey: "cat.desktop.roaming") as? Bool ?? true
  }

  func toggle() { setVisible(!wantsVisible) }

  func setVisible(_ value: Bool) {
    preferences.set(value, forKey: Self.visibilityPreferenceKey)
    syncVisibility()
  }

  func syncVisibility() {
    guard wantsVisible, store.enabled else {
      motionTimer?.invalidate()
      motionTimer = nil
      clearProp()
      panel?.orderOut(nil)
      panel?.contentView = nil
      panel = nil
      drag = nil
      pettingStartedAt = nil
      return
    }
    if let panel {
      panel.orderFrontRegardless()
      return
    }
    let frame = initialFrame()
    let panel = CatDesktopPanel(
      contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false
    )
    panel.identifier = NSUserInterfaceItemIdentifier("UsageBarDesktopCat")
    panel.title = "UsageBar 바탕화면 고양이"
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let hostingView = CatDesktopHostingView(rootView: CatDesktopView(controller: self, store: store))
    let pan = NSPanGestureRecognizer(target: self, action: #selector(dragCat(_:)))
    pan.delaysPrimaryMouseButtonEvents = true
    hostingView.addGestureRecognizer(pan)
    panel.contentView = hostingView
    self.panel = panel
    motion.reset()
    panel.orderFrontRegardless()
    scheduleMotion()
  }

  func handleActivity(_ url: URL) {
    guard url.scheme?.lowercased() == "harmon-usagebar", url.host?.lowercased() == "agent",
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      let state = query.first(where: { $0.name == "state" })?.value.flatMap(CatAgentState.init)
    else { return }

    let sourceValue = query.first(where: { $0.name == "label" })?.value ?? ""
    let source = String(sourceValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
    let text = query.first(where: { $0.name == "message" })?.value ?? ""
    let message = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
    expirationTasks[source]?.cancel()
    expirationTasks[source] = nil
    if state == .idle {
      activities[source] = nil
    } else {
      if activities[source] == nil, activities.count >= 12,
        let oldest = activities.min(by: { $0.value.updatedAt < $1.value.updatedAt })?.key
      {
        activities[oldest] = nil
        expirationTasks[oldest]?.cancel()
        expirationTasks[oldest] = nil
      }
      let label = source.isEmpty ? state.text : "\(source) · \(state.text)"
      activities[source] = CatAgentActivity(
        state: state, text: message.isEmpty ? label : "\(label)\n\(message)", updatedAt: .now
      )
      if state != .waiting {
        let seconds = state == .done ? 6 : 600
        expirationTasks[source] = Task { @MainActor [weak self] in
          do {
            try await Task.sleep(for: .seconds(seconds))
          } catch {
            return
          }
          guard !Task.isCancelled else { return }
          self?.activities[source] = nil
          self?.expirationTasks[source] = nil
          self?.updateActivity()
        }
      }
    }
    updateActivity()
  }

  func setSize(_ value: CGFloat) {
    guard [96, 128, 160].contains(value), size != value else { return }
    let origin = panel?.frame.origin
    size = value
    preferences.set(Double(value), forKey: "cat.desktop.size")
    if let origin {
      panel?.setFrame(visibleFrame(around: origin), display: true)
      restartMotion(after: 2.5)
    }
  }

  func setLowPower(_ value: Bool) {
    lowPower = value
    preferences.set(value, forKey: "cat.desktop.lowPower")
    scheduleMotion()
  }

  func setRoaming(_ value: Bool) {
    roaming = value
    preferences.set(value, forKey: "cat.desktop.roaming")
    restartMotion(after: 2.5)
    scheduleMotion()
  }

  func petCat() {
    guard displayedCat != nil else {
      openHome()
      return
    }
    if motion.isFetching { restartMotion(after: 2.5) }
    pettingStartedAt = ProcessInfo.processInfo.systemUptime
    updateSprite(CatDesktopSprite(pose: .petted, frame: 0, facingRight: sprite.facingRight))
    scheduleMotion()
  }

  func throwBall() {
    guard displayedCat != nil, drag == nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
      let panel, let screen = panel.screen?.visibleFrame ?? screenFrame(for: panel.frame)
    else { return }

    pettingStartedAt = nil
    clearProp()
    motion.throwBall(from: panel.frame.origin, within: movementBounds(in: screen))
    lastTick = ProcessInfo.processInfo.systemUptime
    animate()
  }

  func repositionAfterDisplayChange() {
    guard let panel else { return }
    panel.setFrame(visibleFrame(around: panel.frame.origin), display: true)
    restartMotion(after: 2.5)
  }

  func openHome() {
    onOpen()
    NotificationCenter.default.post(name: .catDesktopOpenHome, object: nil)
  }

  @objc private func dragCat(_ gesture: NSPanGestureRecognizer) {
    guard let panel else { return }
    let pointer = NSEvent.mouseLocation
    switch gesture.state {
    case .began:
      let travel = gesture.translation(in: nil)
      let origin = panel.frame.origin
      let now = ProcessInfo.processInfo.systemUptime
      let scruff = CatArt.carriedGrabPoint
      let grabOffset = NSPoint(x: (panel.frame.width - size) / 2 + size * scruff.x, y: size * (1 - scruff.y))
      drag = CatDesktopDrag(
        offset: NSPoint(x: pointer.x - travel.x - origin.x, y: pointer.y - travel.y - origin.y),
        grabOffset: displayedCat == nil ? nil : grabOffset,
        startedAt: now
      )
      pettingStartedAt = nil
      restartMotion(after: 8)
      if displayedCat != nil {
        updateSprite(CatDesktopSprite(pose: .carried, frame: 0, facingRight: sprite.facingRight))
      }
      scheduleMotion()
      moveDraggedCat(to: pointer, panel: panel, at: now)
    case .changed:
      moveDraggedCat(to: pointer, panel: panel, at: ProcessInfo.processInfo.systemUptime)
    case .ended, .cancelled:
      guard let drag else { return }
      if gesture.state == .ended { panel.setFrameOrigin(drag.origin(at: pointer)) }
      self.drag = nil
      let dropScreen =
        gesture.state == .ended
        ? NSScreen.screens.first { $0.frame.contains(pointer) }?.visibleFrame
        : nil
      let frame = visibleFrame(around: panel.frame.origin, on: dropScreen)
      panel.setFrameOrigin(frame.origin)
      preferences.set(frame.origin.x, forKey: "cat.desktop.x")
      preferences.set(frame.origin.y, forKey: "cat.desktop.y")
      restartMotion(after: 8)
      scheduleMotion()
    default:
      break
    }
  }

  private func moveDraggedCat(to pointer: NSPoint, panel: NSPanel, at uptime: TimeInterval) {
    guard var drag else { return }
    drag.align(at: uptime)
    self.drag = drag
    panel.setFrameOrigin(drag.origin(at: pointer))
  }

  private var motionInterval: TimeInterval {
    if drag?.isAligning == true { return 1.0 / 30.0 }
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if pettingStartedAt != nil || drag != nil { return reduceMotion ? 0.25 : 1.0 / 12.0 }
    if reduceMotion || (!roaming && !motion.isFetching) || displayedCat == nil { return 1 }
    return 1.0 / (lowPower || ProcessInfo.processInfo.isLowPowerModeEnabled ? 12.0 : 30.0)
  }

  private func scheduleMotion() {
    guard panel != nil else { return }
    let interval = motionInterval
    let tracksDrag = drag != nil
    guard motionTimer?.timeInterval != interval || motionTimerTracksDrag != tracksDrag else { return }
    motionTimer?.invalidate()
    lastTick = ProcessInfo.processInfo.systemUptime
    let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.animate() }
    }
    motionTimer = timer
    motionTimerTracksDrag = tracksDrag
    RunLoop.main.add(timer, forMode: .default)
    if tracksDrag { RunLoop.main.add(timer, forMode: .eventTracking) }
  }

  private func restartMotion(after delay: TimeInterval) {
    motion.reset(delay: delay)
    if sprite.pose != .idle { sprite = CatDesktopSprite(frame: 0, facingRight: sprite.facingRight) }
    clearProp()
  }

  private func updateSprite(_ next: CatDesktopSprite) {
    if sprite != next { sprite = next }
  }

  private func animate() {
    guard let panel else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let delta = min(max(0, now - lastTick), 0.15)
    lastTick = now
    defer { scheduleMotion() }
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let facingRight = sprite.facingRight
    if let drag {
      if drag.isAligning { moveDraggedCat(to: NSEvent.mouseLocation, panel: panel, at: now) }
      if displayedCat != nil {
        let frame = reduceMotion ? 0 : Int(max(0, now - drag.startedAt) * 7) % 4
        updateSprite(CatDesktopSprite(pose: .carried, frame: frame, facingRight: facingRight))
      }
      return
    }
    if let started = pettingStartedAt {
      let elapsed = now - started
      if elapsed < 1.05 {
        let frame = reduceMotion ? 0 : min(3, Int(elapsed * 4))
        updateSprite(CatDesktopSprite(pose: .petted, frame: frame, facingRight: facingRight))
        return
      }
      pettingStartedAt = nil
    }
    let origin = panel.frame.origin
    guard roaming || motion.isFetching, !reduceMotion, displayedCat != nil,
      let screen = panel.screen?.visibleFrame ?? screenFrame(for: panel.frame)
    else {
      if motion.isFetching { motion.reset() }
      updateSprite(CatDesktopSprite(frame: reduceMotion ? 0 : Int(now) % 4, facingRight: facingRight))
      clearProp()
      return
    }
    let next = motion.advance(by: delta, from: origin, within: movementBounds(in: screen), using: &random)
    if hypot(next.origin.x - origin.x, next.origin.y - origin.y) > 0.05 {
      panel.setFrameOrigin(next.origin)
    }
    updateSprite(CatDesktopSprite(pose: next.pose, frame: next.animationFrame, facingRight: next.facingRight))
    if let ball = next.ball {
      showProp(.ball, at: CGPoint(x: ball.position.x, y: ball.position.y + size * 0.08 + ball.lift), within: screen)
    } else if let butterfly = next.butterfly {
      showProp(.butterfly(Int(now * 9) % 4), at: CGPoint(x: butterfly.x, y: butterfly.y + size * 0.86), within: screen)
    } else {
      clearProp()
    }
  }

  private func showProp(_ prop: CatDesktopProp, at position: NSPoint, within screen: NSRect) {
    let side: CGFloat = 26
    if propPanel == nil {
      let panel = CatDesktopPanel(
        contentRect: NSRect(x: 0, y: 0, width: side, height: side),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
      )
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hasShadow = false
      panel.hidesOnDeactivate = false
      panel.ignoresMouseEvents = true
      panel.level = .floating
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      panel.contentView = NSImageView(frame: NSRect(x: 0, y: 0, width: side, height: side))
      propPanel = panel
    }
    if renderedProp != prop, let imageView = propPanel?.contentView as? NSImageView {
      imageView.image =
        switch prop {
        case .butterfly(let frame): CatArt.butterfly(frame: frame, size: side)
        case .ball: CatArt.ball(size: side)
        }
      renderedProp = prop
    }
    let x = max(screen.minX, min(position.x + (panelSize.width - side) / 2, screen.maxX - side))
    let y = max(screen.minY, min(position.y, screen.maxY - side))
    propPanel?.setFrameOrigin(NSPoint(x: x, y: y))
    if propPanel?.isVisible == false { propPanel?.orderFrontRegardless() }
  }

  private func clearProp() {
    propPanel?.orderOut(nil)
    propPanel = nil
    renderedProp = nil
  }

  private func updateActivity() {
    let latestWaiting = activities.values.filter { $0.state == .waiting }.max { $0.updatedAt < $1.updatedAt }
    let latest = activities.values.max { $0.updatedAt < $1.updatedAt }
    activityText = (latestWaiting ?? latest)?.text
  }

  private var panelSize: NSSize { NSSize(width: max(200, size + 22), height: size + 80) }

  private func initialFrame() -> NSRect {
    if let x = preferences.object(forKey: "cat.desktop.x") as? Double,
      let y = preferences.object(forKey: "cat.desktop.y") as? Double, x.isFinite, y.isFinite
    {
      return visibleFrame(around: NSPoint(x: x, y: y))
    }
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
    return visibleFrame(around: NSPoint(x: screen.maxX - panelSize.width - 24, y: screen.minY + 24))
  }

  private func screenFrame(for candidate: NSRect) -> NSRect? {
    let frames = NSScreen.screens.map(\.visibleFrame)
    let preferred = frames.max(by: {
      overlap(of: $0, with: candidate) < overlap(of: $1, with: candidate)
    })
    if let preferred, overlap(of: preferred, with: candidate) > 0 { return preferred }
    return NSScreen.main?.visibleFrame
  }

  private func overlap(of screen: NSRect, with candidate: NSRect) -> CGFloat {
    let intersection = screen.intersection(candidate)
    return intersection.isNull ? 0 : intersection.width * intersection.height
  }

  private func movementBounds(in screen: NSRect) -> NSRect {
    NSRect(
      origin: screen.origin,
      size: NSSize(width: max(0, screen.width - panelSize.width), height: max(0, screen.height - panelSize.height))
    )
  }

  private func visibleFrame(around origin: NSPoint, on preferredScreen: NSRect? = nil) -> NSRect {
    let candidate = NSRect(origin: origin, size: panelSize)
    guard let screen = preferredScreen ?? screenFrame(for: candidate) else { return candidate }
    let bounds = movementBounds(in: screen)
    let x = min(max(bounds.minX, origin.x), bounds.maxX)
    let y = min(max(bounds.minY, origin.y), bounds.maxY)
    return NSRect(origin: NSPoint(x: x, y: y), size: panelSize)
  }
}

@MainActor
private struct CatDesktopView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ObservedObject var controller: CatDesktopController
  @ObservedObject var store: CatCollectionStore
  @State private var hovering = false

  var body: some View {
    let cat = store.desktopCat
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      if let caption = caption {
        Text(caption)
          .font(.caption)
          .multilineTextAlignment(.center)
          .lineLimit(3)
          .padding(.horizontal, 8)
          .padding(.vertical, 5)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
          .padding(.horizontal, 5)
      }
      Button {
        controller.petCat()
      } label: {
        sprite.contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(cat?.name ?? "고양이 상자")
      .accessibilityHint(cat == nil ? "클릭해서 고양이 수집을 엽니다." : "클릭해서 쓰다듬고, 드래그해서 옮깁니다.")
      .onHover { hovering = $0 }
      .contextMenu {
        if cat != nil {
          Button("공 던져주기") { controller.throwBall() }
            .disabled(reduceMotion)
        }
        Button("고양이 수집 열기") { controller.openHome() }
        Menu("크기") {
          ForEach([(96, "작게"), (128, "중간"), (160, "크게")], id: \.0) { size, title in
            Button {
              controller.setSize(CGFloat(size))
            } label: {
              if Int(controller.size) == size {
                Label(title, systemImage: "checkmark")
              } else {
                Text(title)
              }
            }
          }
        }
        Toggle("혼자 돌아다니기", isOn: Binding(get: { controller.roaming }, set: { controller.setRoaming($0) }))
        Toggle("저전력 모드", isOn: Binding(get: { controller.lowPower }, set: { controller.setLowPower($0) }))
        Divider()
        Button("바탕화면 고양이 숨기기") { controller.setVisible(false) }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var caption: String? {
    if hovering, let cat = controller.displayedCat { return cat.name }
    return controller.activityText
  }

  private var sprite: some View {
    let cat = controller.displayedCat
    let animation = controller.sprite
    return Image(
      nsImage: CatArt.image(
        kind: cat.flatMap { CatCatalog.kind($0.kindID) }, coat: cat?.coat ?? 0,
        adult: controller.displayedCatIsAdult, shiny: cat?.shiny ?? false, frame: animation.frame,
        size: controller.size, pose: animation.pose)
    )
    .interpolation(.none)
    .resizable()
    .frame(width: controller.size, height: controller.size)
    .scaleEffect(x: animation.mirrorsArtwork ? -1 : 1, y: 1)
    .accessibilityHidden(true)
  }
}

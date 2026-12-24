import AppKit
import Combine
import SwiftUI

let claudeUsageEnabledPreferenceKey = "claudeUsageEnabled"

@MainActor
final class ClaudeUsageMenu: NSObject, ObservableObject, NSPopoverDelegate {
  @Published private(set) var snapshot: ClaudeUsageSnapshot?
  @Published private(set) var enabled = false
  @Published private(set) var lastReceivedAt: Date?
  @Published private var connectionCheckStartedAt: Date?
  @Published private(set) var connectionState = ClaudeStatusLineConnection.State.notConnected
  @Published private(set) var connectionError: String?

  private var refreshTimer: AnyCancellable?
  private var captureWait: Task<Void, Never>?
  private let connection: ClaudeStatusLineConnection?

  init(connection: ClaudeStatusLineConnection? = .current) {
    self.connection = connection
  }

  var connectionCheck: ClaudeUsageConnectionCheck {
    ClaudeUsageConnectionCheck(startedAt: connectionCheckStartedAt, snapshot: snapshot)
  }

  func connect() {
    // 설정을 저장하면 실행 중인 Claude Code가 바로 값을 보낼 수 있으므로 저장 전에 확인을 시작한다.
    connectionCheckStartedAt = .now
    guard change({ try $0.connect() }) else {
      connectionCheckStartedAt = nil
      return
    }
    waitForCapture()
  }

  func disconnect() {
    guard change({ try $0.disconnect() }) else { return }
    resetConnectionCheck()
  }

  func checkConnection() {
    if connectionCheck != .awaitingCapture { connectionCheckStartedAt = .now }
    refresh()
    waitForCapture()
  }

  private func change(_ edit: (ClaudeStatusLineConnection) throws -> Void) -> Bool {
    guard let connection else { return false }
    defer { connectionState = connection.state() }
    do {
      try edit(connection)
      connectionError = nil
      return true
    } catch {
      connectionError = ClaudeStatusLineConnection.message(for: error)
      return false
    }
  }

  // 연결 직후에는 평소 주기를 기다리지 않고 첫 수신을 바로 보여준다.
  private func waitForCapture() {
    captureWait?.cancel()
    captureWait = Task { [weak self] in
      for _ in 0..<300 {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, let self, self.enabled, self.connectionCheck == .awaitingCapture else { return }
        self.applyCache()
      }
    }
  }

  func resetConnectionCheck() {
    captureWait?.cancel()
    if connectionCheckStartedAt != nil { connectionCheckStartedAt = nil }
    if connectionError != nil { connectionError = nil }
  }

  func setEnabled(_ enabled: Bool) {
    self.enabled = enabled
    if enabled, refreshTimer == nil {
      refresh()
      refreshTimer = Timer.publish(every: 15, on: .main, in: .common)
        .autoconnect()
        .sink { [weak self] _ in self?.refresh() }
    } else if !enabled {
      resetConnectionCheck()
      refreshTimer = nil
      snapshot = nil
    }
  }

  func refresh() {
    if let state = connection?.state(), connectionState != state { connectionState = state }
    guard enabled else { return }
    applyCache()
  }

  private func applyCache() {
    let capture = ClaudeUsageSnapshot.readLastCapture()
    let latest = capture?.active(at: .now)
    if snapshot != latest {
      snapshot = latest
    }
    if lastReceivedAt != capture?.receivedAt {
      lastReceivedAt = capture?.receivedAt
    }
  }
}

extension ClaudeStatusLineConnection.State {
  var isConnected: Bool { self == .connected || self == .connectedManually }
  var connectTitle: String { self == .needsUpdate ? "Claude Code 다시 연결하기" : "Claude Code 연결하기" }
}

struct ClaudeUsagePopover: View {
  @ObservedObject var menu: ClaudeUsageMenu

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Claude 사용량")
        .font(.headline)

      if let snapshot = menu.snapshot {
        if let fiveHour = snapshot.fiveHour {
          usageRow("5시간", window: fiveHour)
        }
        if let sevenDay = snapshot.sevenDay {
          usageRow("주간", window: sevenDay)
        }
        Text("수신 \(snapshot.receivedAt.formatted(date: .abbreviated, time: .shortened))")
          .font(.caption)
          .foregroundStyle(.secondary)
      } else if menu.connectionState.isConnected {
        Text("Claude Code 사용량을 기다리는 중입니다.")
          .foregroundStyle(.secondary)
      }

      if let error = menu.connectionError {
        Text(error)
          .font(.caption)
          .foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }

      HStack {
        // 직접 만든 래퍼 파일로 값이 들어오고 있다면 연결을 권하지 않는다.
        if menu.connectionState == .needsUpdate || (menu.connectionState == .notConnected && menu.snapshot == nil) {
          Button(menu.connectionState.connectTitle, action: menu.connect)
        }
        Spacer()
        Link("Usage 열기", destination: URL(string: "https://claude.ai/settings/usage")!)
      }
      .controlSize(.small)

      Link(
        "Claude 상태줄 연결 안내",
        destination: URL(string: "https://github.com/Harmon96/usagebar-for-codex#claude-code-사용량-추가")!
      )
      .font(.caption)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func usageRow(_ title: String, window: ClaudeUsageSnapshot.Window) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(title)
        Spacer()
        Text("잔여 \(window.remainingPercentage)%")
          .fontWeight(.semibold)
      }
      ProgressView(value: 100 - window.usedPercentage, total: 100)
      Text("리셋 \(window.resetDate.formatted(date: .abbreviated, time: .shortened))")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }
}

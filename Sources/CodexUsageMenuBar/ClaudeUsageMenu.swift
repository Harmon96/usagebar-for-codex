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
  @Published private var fetchFailure: Error?

  private var refreshTimer: AnyCancellable?
  private var fetchTask: Task<Void, Never>?
  private var lastFetchAttempt: Date?
  private static let fetchInterval: TimeInterval = 300

  var connectionCheck: ClaudeUsageConnectionCheck {
    ClaudeUsageConnectionCheck(startedAt: connectionCheckStartedAt, snapshot: snapshot)
  }

  var fetchError: String? { fetchFailure.map(ClaudeOAuthUsage.message) }

  var needsKeychainAccess: Bool {
    (fetchFailure as? ClaudeOAuthUsage.Failure) == .keychainAccessRequired
  }

  func authorizeKeychain() {
    guard enabled, needsKeychainAccess else { return }
    fetchTask?.cancel()
    fetchTask = nil
    fetchFailure = nil
    lastFetchAttempt = nil
    fetchIfDue(allowKeychainPrompt: true)
  }

  func checkConnection() {
    if connectionCheck != .awaitingCapture { connectionCheckStartedAt = .now }
    lastFetchAttempt = nil
    refresh()
  }

  func resetConnectionCheck() {
    if connectionCheckStartedAt != nil { connectionCheckStartedAt = nil }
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
      fetchTask?.cancel()
      fetchTask = nil
      lastFetchAttempt = nil
      fetchFailure = nil
      snapshot = nil
    }
  }

  func refresh() {
    guard enabled else { return }
    applyCache()
    fetchIfDue()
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

  private func fetchIfDue(allowKeychainPrompt: Bool = false) {
    guard fetchTask == nil else { return }
    let now = Date.now
    if let lastFetchAttempt, now.timeIntervalSince(lastFetchAttempt) < Self.fetchInterval { return }
    lastFetchAttempt = now
    fetchTask = Task {
      guard !Task.isCancelled else { return }
      do {
        let fetched = try await ClaudeOAuthUsage.fetch(allowKeychainPrompt: allowKeychainPrompt)
        guard !Task.isCancelled else { return }
        try ClaudeUsageSnapshot.store(fetched)
        fetchFailure = nil
      } catch {
        guard !Task.isCancelled else { return }
        fetchFailure = error
      }
      fetchTask = nil
      applyCache()
    }
  }
}

struct ClaudeUsagePopover: View {
  @ObservedObject var menu: ClaudeUsageMenu
  @State private var copiedCommand = false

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
      } else if menu.fetchError == nil {
        Text("Claude Code 사용량을 기다리는 중입니다.")
          .foregroundStyle(.secondary)
      }

      if let fetchError = menu.fetchError {
        Text(fetchError)
          .font(.caption)
          .foregroundStyle(.orange)
      }

      if menu.needsKeychainAccess {
        Button("키체인 접근 허용", action: menu.authorizeKeychain)
      }

      HStack {
        if let executable = Bundle.main.executableURL {
          Button(copiedCommand ? "복사됨" : "상태줄 명령 복사") {
            NSPasteboard.general.clearContents()
            copiedCommand = NSPasteboard.general.setString(
              ClaudeUsageSnapshot.statusLineCommand(executable: executable), forType: .string
            )
          }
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

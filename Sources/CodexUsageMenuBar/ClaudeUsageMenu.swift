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
  @Published private(set) var fetchError: String?

  private var refreshTimer: AnyCancellable?
  private var fetchTask: Task<Void, Never>?
  private var lastFetchAttempt: Date?
  private static let fetchInterval: TimeInterval = 300

  var connectionCheck: ClaudeUsageConnectionCheck {
    ClaudeUsageConnectionCheck(startedAt: connectionCheckStartedAt, snapshot: snapshot)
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
      fetchError = nil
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

  private func fetchIfDue() {
    guard fetchTask == nil else { return }
    let now = Date.now
    if let lastFetchAttempt, now.timeIntervalSince(lastFetchAttempt) < Self.fetchInterval { return }
    lastFetchAttempt = now
    fetchTask = Task {
      guard !Task.isCancelled else { return }
      do {
        let fetched = try await ClaudeOAuthUsage.fetch()
        guard !Task.isCancelled else { return }
        try ClaudeUsageSnapshot.store(fetched)
        fetchError = nil
      } catch {
        guard !Task.isCancelled else { return }
        fetchError = ClaudeOAuthUsage.message(for: error)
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
      } else {
        Text("Claude Code 상태줄을 연결하면 사용량이 표시됩니다. 연결한 뒤 Claude Code에서 응답을 한 번 받아 주세요.")
          .foregroundStyle(.secondary)
      }

      if let fetchError = menu.fetchError {
        Text(fetchError)
          .font(.caption)
          .foregroundStyle(.orange)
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

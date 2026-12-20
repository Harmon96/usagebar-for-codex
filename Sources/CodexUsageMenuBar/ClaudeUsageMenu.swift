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

  private var refreshTimer: AnyCancellable?

  var connectionCheck: ClaudeUsageConnectionCheck {
    ClaudeUsageConnectionCheck(startedAt: connectionCheckStartedAt, snapshot: snapshot)
  }

  func checkConnection() {
    if connectionCheck != .awaitingCapture { connectionCheckStartedAt = .now }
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
      snapshot = nil
    }
  }

  func refresh() {
    guard enabled else { return }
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

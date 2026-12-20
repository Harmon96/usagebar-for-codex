import Foundation
import Testing

@testable import CodexUsageMenuBar

struct ClaudeOAuthUsageTests {
  private let now = Date(timeIntervalSince1970: 1_797_700_000)  // 2026-12-17 대략

  @Test func parsesFiveHourAndSevenDayWindows() throws {
    let json = Data(
      """
      {"five_hour":{"utilization":97.0,"resets_at":"2026-12-20T10:30:00+00:00"},
       "seven_day":{"utilization":9.0,"resets_at":"2026-12-26T20:00:00+00:00"},
       "extra_usage":null}
      """.utf8)
    let snapshot = try #require(try ClaudeOAuthUsage.snapshot(from: json, receivedAt: now))
    #expect(snapshot.fiveHour?.remainingPercentage == 3)
    #expect(snapshot.sevenDay?.remainingPercentage == 91)
    #expect(snapshot.receivedAt == now)
  }

  @Test func parsesFractionalSecondDates() throws {
    let json = Data(
      """
      {"seven_day":{"utilization":10,"resets_at":"2026-12-26T20:00:00.123456+00:00"}}
      """.utf8)
    let snapshot = try #require(try ClaudeOAuthUsage.snapshot(from: json, receivedAt: now))
    #expect(snapshot.sevenDay?.remainingPercentage == 90)
  }

  @Test func windowsAlreadyResetAreDropped() throws {
    let json = Data(
      """
      {"five_hour":{"utilization":50,"resets_at":"2026-12-17T00:00:00+00:00"}}
      """.utf8)
    #expect(try ClaudeOAuthUsage.snapshot(from: json, receivedAt: now) == nil)
  }

  @Test func malformedResponseIsRejected() {
    #expect(throws: ClaudeOAuthUsage.Failure.malformedResponse) {
      try ClaudeOAuthUsage.snapshot(from: Data("not json".utf8), receivedAt: now)
    }
    let badDate = Data(#"{"seven_day":{"utilization":10,"resets_at":"soon"}}"#.utf8)
    #expect(throws: ClaudeOAuthUsage.Failure.malformedResponse) {
      try ClaudeOAuthUsage.snapshot(from: badDate, receivedAt: now)
    }
  }

  @Test func storedSnapshotRoundTripsThroughStatusLineCache() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let cache = directory.appending(path: "claude-usage.json")
    defer { try? FileManager.default.removeItem(at: directory) }

    let json = Data(
      """
      {"seven_day":{"utilization":30,"resets_at":"2026-12-26T20:00:00+00:00"}}
      """.utf8)
    let snapshot = try #require(try ClaudeOAuthUsage.snapshot(from: json, receivedAt: now))
    try ClaudeUsageSnapshot.store(snapshot, to: cache)
    #expect(ClaudeUsageSnapshot.readLastCapture(at: cache) == snapshot)
  }

  @Test func failureMessagesNeverContainTokens() {
    let messages = [
      ClaudeOAuthUsage.message(for: ClaudeOAuthUsage.Failure.credentialsUnavailable),
      ClaudeOAuthUsage.message(for: ClaudeOAuthUsage.Failure.http(401)),
      ClaudeOAuthUsage.message(for: ClaudeOAuthUsage.Failure.http(500)),
      ClaudeOAuthUsage.message(for: ClaudeOAuthUsage.Failure.malformedResponse),
    ]
    #expect(messages.allSatisfy { !$0.isEmpty && !$0.contains("Bearer") })
  }
}

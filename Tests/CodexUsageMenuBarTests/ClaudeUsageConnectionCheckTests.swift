import Foundation
import Testing

@testable import CodexUsageMenuBar

struct ClaudeUsageConnectionCheckTests {
  private let checkStartedAt = Date(timeIntervalSince1970: 1_800_000_000)

  @Test @MainActor func openingANewSetupSessionClearsTheExistingCheck() {
    let menu = ClaudeUsageMenu(connection: nil)
    #expect(menu.connectionCheck == .notStarted)

    menu.checkConnection()
    #expect(menu.connectionCheck == .awaitingCapture)

    menu.resetConnectionCheck()
    #expect(menu.connectionCheck == .notStarted)
  }

  @Test func oldCacheRemainsVisibleButOnlyNewCaptureVerifiesConnection() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let cache = directory.appending(path: "claude-usage.json")
    defer { try? FileManager.default.removeItem(at: directory) }

    let oldestSample = checkStartedAt.addingTimeInterval(-6 * 86_400)
    let reset = checkStartedAt.addingTimeInterval(86_400).timeIntervalSince1970
    let input = Data(
      """
      {"rate_limits":{"seven_day":{"used_percentage":30,"resets_at":\(reset)}}}
      """.utf8)
    try ClaudeUsageSnapshot.storeStatusLine(input, to: cache, receivedAt: oldestSample)
    let cached = try #require(ClaudeUsageSnapshot.readLastCapture(at: cache))
    #expect(cached.active(at: checkStartedAt)?.sevenDay?.remainingPercentage == 70)
    #expect(ClaudeUsageConnectionCheck(startedAt: nil, snapshot: cached, now: checkStartedAt) == .notStarted)
    #expect(
      ClaudeUsageConnectionCheck(startedAt: checkStartedAt, snapshot: cached, now: checkStartedAt) == .awaitingCapture)

    let newSample = checkStartedAt.addingTimeInterval(1)
    try ClaudeUsageSnapshot.storeStatusLine(Data("{}".utf8), to: cache, receivedAt: newSample)
    #expect(ClaudeUsageSnapshot.readLastCapture(at: cache) == cached)

    try ClaudeUsageSnapshot.storeStatusLine(input, to: cache, receivedAt: newSample)
    let updated = try #require(ClaudeUsageSnapshot.readLastCapture(at: cache))
    #expect(updated.receivedAt == newSample)
    #expect(ClaudeUsageConnectionCheck(startedAt: checkStartedAt, snapshot: updated, now: newSample) == .verified)
    #expect(
      ClaudeUsageConnectionCheck(startedAt: newSample, snapshot: updated, now: newSample) == .awaitingCapture)
  }

  @Test func missingExpiredAndFutureDataCannotVerifyConnection() {
    let sampledAt = checkStartedAt.addingTimeInterval(1)
    let resetDate = checkStartedAt.addingTimeInterval(2)
    let snapshot = ClaudeUsageSnapshot(
      fiveHour: .init(usedPercentage: 10, resetsAt: resetDate.timeIntervalSince1970),
      sevenDay: nil,
      receivedAt: sampledAt
    )
    #expect(
      ClaudeUsageConnectionCheck(startedAt: checkStartedAt, snapshot: nil, now: sampledAt) == .awaitingCapture)
    #expect(
      ClaudeUsageConnectionCheck(startedAt: checkStartedAt, snapshot: snapshot, now: checkStartedAt) == .awaitingCapture
    )
    #expect(
      ClaudeUsageConnectionCheck(startedAt: checkStartedAt, snapshot: snapshot, now: resetDate) == .awaitingCapture)
  }
}

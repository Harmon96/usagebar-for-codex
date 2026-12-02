import Foundation
import Testing

@testable import CodexUsageMenuBar

@Suite("Local usage files")
struct UsageBehaviorAnalyticsTests {
  @Test("The usage dashboard merges live and archived sessions and reports incomplete files")
  func loadsSessionDirectories() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let sessions = directory.appending(path: "sessions/2026/01")
    let archive = directory.appending(path: "archived_sessions")
    let files = FileManager.default
    try files.createDirectory(at: sessions, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    try files.createDirectory(at: archive, withIntermediateDirectories: true)
    let now = Date()
    let current = record("current", date: now.addingTimeInterval(-60), input: 70)
    let archived = record("archived", date: now.addingTimeInterval(-90), input: 20)
    let outsideWindow = record("old", date: now.addingTimeInterval(-31 * 86_400), input: 90)
    let invalid = #"{"type":"token_usage_record","timestamp":"invalid","payload":{}}"#
    try [current, invalid, invalid, outsideWindow].joined(separator: "\n")
      .write(to: sessions.appending(path: "latest.jsonl"), atomically: true, encoding: .utf8)
    try [current, archived].joined(separator: "\n")
      .write(to: archive.appending(path: "archived.jsonl"), atomically: true, encoding: .utf8)
    try Data().write(to: archive.appending(path: "compressed.jsonl.zst"))
    let unrelated = record("unrelated", date: now.addingTimeInterval(-5), input: 99)
    try unrelated.write(to: directory.appending(path: "unrelated.jsonl"), atomically: true, encoding: .utf8)

    let result = try UsageAnalyticsLoader.load(directory: directory, now: now)
    #expect(result.records.map(\.inputTokens) == [20, 70])
    #expect(result.records.map(\.model) == ["archived", "current"])
    #expect(result.skippedFiles == 1)
    #expect(result.unsupportedFiles == 1)
    #expect(result.collectedAt == now)
  }

  @Test("An oversized JSON line does not hide the next complete record at end of file")
  func resumesAfterOversizedLine() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let sessions = directory.appending(path: "sessions")
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let now = Date()
    let earlier = record("oversized", date: now.addingTimeInterval(-60), input: 90)
    let later = record("following", date: now.addingTimeInterval(-30), input: 10)
    // JSON permits leading whitespace. If the size guard regresses, this line will incorrectly earn tokens.
    let contents = String(repeating: " ", count: 2 * 1_024 * 1_024 + 100) + earlier + "\n" + later
    try contents.write(to: sessions.appending(path: "rollout.jsonl"), atomically: true, encoding: .utf8)

    let result = try UsageAnalyticsLoader.load(directory: directory, now: now)
    #expect(result.records.map(\.model) == ["following"])
    #expect(result.records.map(\.inputTokens) == [10])
  }

  @Test("Collection refresh rereads replaced files even when their path, date and size match")
  func invalidatesReplacedAndDeletedLog() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let files = FileManager.default
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    let url = directory.appending(path: "rollout.jsonl")
    let now = Date()
    let since = now.addingTimeInterval(-600)
    let modified = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down) - 30)
    let original = record("turn", date: modified, input: 11)
    let replacement = record("turn", date: modified, input: 29)
    #expect(original.utf8.count == replacement.utf8.count)
    try original.write(to: url, atomically: true, encoding: .utf8)
    try files.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    let first = await UsageAnalyticsLoader.loadForCats(roots: [directory], since: since, now: now)
    #expect(first.samples.map(\.tokens) == [15])

    try replacement.write(to: url, atomically: true, encoding: .utf8)
    try files.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    let replaced = await UsageAnalyticsLoader.loadForCats(roots: [directory], since: since, now: now)
    #expect(replaced.samples.map(\.tokens) == [33])

    try files.removeItem(at: url)
    let removed = await UsageAnalyticsLoader.loadForCats(roots: [directory], since: since, now: now)
    #expect(removed.samples.isEmpty)
    #expect(removed.status == "새 기록 대기 중")
  }

  private func record(_ name: String, date: Date, input: Int) -> String {
    let timestamp = ISO8601DateFormatter().string(from: date)
    return """
      {"type":"token_usage_record","timestamp":"\(timestamp)","payload":{\
      "thread_id":"fixture","turn_id":"\(name)","response_id":"\(name)","model":"\(name)",\
      "usage":{"input_tokens":\(input),"output_tokens":4}}}
      """
  }
}

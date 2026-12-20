import Foundation
import Testing

@testable import CodexUsageMenuBar

@Suite("Local usage analytics")
struct UsageAnalyticsTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test("The activity graph follows the configured Codex data folder")
  func activityGraphUsesConfiguredHome() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let defaultCodex = directory.appending(path: ".codex")
    let configuredCodex = directory.appending(path: "custom codex")
    defer { try? FileManager.default.removeItem(at: directory) }
    let timestamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-2))
    for (root, inputTokens) in [(defaultCodex, 100), (configuredCodex, 200)] {
      let sessions = root.appending(path: "sessions")
      try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
      let row = try JSONSerialization.data(withJSONObject: [
        "type": "token_usage_record",
        "timestamp": timestamp,
        "payload": ["response_id": "profile-record", "usage": usage(inputTokens, 20)],
      ])
      try row.write(to: sessions.appending(path: "rollout-graph-fixture.jsonl"))
    }

    let custom = try await UsageAnalyticsLoader.load(home: directory, environment: ["CODEX_HOME": configuredCodex.path])
    let fallback = try await UsageAnalyticsLoader.load(home: directory, environment: ["CODEX_HOME": ""])
    #expect(custom.records.map(\.inputTokens) == [200])
    #expect(fallback.records.map(\.inputTokens) == [100])
  }

  @Test("Response identifiers deduplicate copied parent and child records")
  func modernDeduplication() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    for file in ["parent", "child"] {
      parser.beginFile(identity: file)
      try feed(&parser, type: "turn_context", payload: ["model": "gpt-example", "effort": "high", "turn_id": "turn"])
      try feed(&parser, type: "token_usage_record", payload: ["response_id": "same", "usage": usage(100, 20)])
    }
    #expect(parser.records.count == 1)
    #expect(parser.records.first?.inputTokens == 100)
    #expect(parser.records.first?.cachedInputTokens == 80)
    #expect(parser.records.first?.outputTokens == 20)
    #expect(parser.records.first?.reasoningTokens == 5)
    #expect(parser.records.first?.reasoningEffort == "high")
  }

  @Test("Modern usage replaces same-turn legacy totals while keeping older turns")
  func modernPrecedence() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    parser.beginFile(identity: "session")
    try feed(&parser, type: "turn_context", payload: ["turn_id": "older", "model": "old-model"])
    try legacy(&parser, total: usage(100, 20), last: usage(100, 20))
    try feed(&parser, type: "turn_context", payload: ["turn_id": "newer", "model": "new-model"])
    try legacy(&parser, total: usage(200, 40), last: usage(100, 20))
    try feed(
      &parser, type: "token_usage_record", payload: ["response_id": "new", "turn_id": "newer", "usage": usage(100, 20)])
    #expect(parser.records.count == 2)
    #expect(parser.records.map(\.inputTokens).reduce(0, +) == 200)
    #expect(Set(parser.records.map(\.model)) == ["old-model", "new-model"])
  }

  @Test("Legacy counters ignore duplicate snapshots and do not count inherited history")
  func legacyDeltas() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    parser.beginFile(identity: "session")
    try legacy(&parser, total: usage(1000, 200), last: usage(100, 20))
    try legacy(&parser, total: usage(1000, 200), last: usage(100, 20))
    try legacy(&parser, total: usage(1150, 240), last: usage(150, 40))
    #expect(parser.records.count == 2)
    #expect(parser.records.map(\.inputTokens).reduce(0, +) == 250)
    #expect(parser.records.map(\.outputTokens).reduce(0, +) == 60)
  }

  @Test("Unusable modern usage leaves same-turn legacy usage creditable")
  func unusableModernUsageFallsBackToLegacy() throws {
    for modernUsage in [usage(0, 0), ["input_tokens": 300_000]] {
      var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
      parser.beginFile(identity: "session")
      try feed(&parser, type: "turn_context", payload: ["turn_id": "turn", "model": "example"])
      try legacy(&parser, total: usage(300_000, 20_000), last: usage(300_000, 20_000))
      try feed(&parser, type: "token_usage_record", payload: ["response_id": "empty", "usage": modernUsage])

      let record = try #require(parser.records.first)
      #expect(parser.records.count == 1)
      #expect(record.inputTokens == 300_000)
      #expect(record.outputTokens == 20_000)
      #expect(parser.invalidRecordCount == (modernUsage.count == 1 ? 1 : 0))
    }
  }

  @Test("Fractional and whole-second ISO timestamps can alternate within a file")
  func parsesMixedTimestampPrecision() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    parser.beginFile(identity: "session")
    let inputs: [(String, TimeInterval)] = [
      ("2027-01-15T07:59:57Z", -3),
      ("2027-01-15T07:59:58.500Z", -1.5),
      ("2027-01-15T16:59:59+09:00", -1),
    ]
    for (timestamp, _) in inputs {
      let row = try JSONSerialization.data(withJSONObject: [
        "type": "token_usage_record",
        "timestamp": timestamp,
        "payload": ["response_id": timestamp, "usage": usage(100, 20)],
      ])
      parser.consume(row)
    }

    #expect(parser.invalidRecordCount == 0)
    #expect(parser.records.map(\.timestamp) == inputs.map { now.addingTimeInterval($0.1) })
  }

  @Test("Out-of-window and future observations are excluded")
  func rangeAndMalformed() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    parser.beginFile(identity: "session")
    parser.consume(Data("not json".utf8))
    for offset in [-3601.0, 1.0] {
      try feed(
        &parser, type: "token_usage_record", payload: ["response_id": String(offset), "usage": usage(100, 20)],
        date: now.addingTimeInterval(offset))
    }
    #expect(parser.records.isEmpty)
  }

  @Test("Owner file model wins over copied usage in either traversal order")
  func ownerAttribution() throws {
    for order in [["parent", "child"], ["child", "parent"]] {
      var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
      for file in order {
        parser.beginFile(identity: file)
        try feed(&parser, type: "session_meta", payload: ["id": file])
        try feed(
          &parser, type: "turn_context",
          payload: ["turn_id": "shared-turn", "model": file + "-model", "effort": file == "child" ? "high" : "low"])
        try feed(
          &parser, type: "token_usage_record",
          payload: ["thread_id": "child", "turn_id": "shared-turn", "response_id": "copied", "usage": usage(100, 20)])
      }
      #expect(parser.records.count == 1)
      #expect(parser.records.first?.model == "child-model")
      #expect(parser.records.first?.reasoningEffort == "high")
    }
  }

  @Test("Foreign-only usage never inherits the host model or effort")
  func foreignAttribution() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    parser.beginFile(identity: "parent")
    try feed(&parser, type: "session_meta", payload: ["id": "parent"])
    try feed(
      &parser, type: "turn_context", payload: ["turn_id": "shared-turn", "model": "parent-model", "effort": "high"])
    try feed(
      &parser, type: "token_usage_record",
      payload: ["thread_id": "child", "turn_id": "shared-turn", "response_id": "copied", "usage": usage(100, 20)])
    #expect(parser.records.first?.model == "확인 불가")
    #expect(parser.records.first?.reasoningEffort == nil)
    try feed(
      &parser, type: "token_usage_record",
      payload: [
        "thread_id": "child", "turn_id": "shared-turn", "response_id": "explicit", "model": "explicit-model",
        "usage": usage(100, 20),
      ])
    #expect(parser.records.contains { $0.model == "explicit-model" })
  }

  @Test("Reset cumulative counters preserve recurring totals and deduplicate copied files")
  func legacyReset() throws {
    var parser = UsageAnalyticsParser(cutoff: now.addingTimeInterval(-3600), now: now)
    for file in ["original", "copy"] {
      parser.beginFile(identity: file)
      try feed(&parser, type: "session_meta", payload: ["id": "same-session"])
      for (index, total) in [100, 200, 100].enumerated() {
        try feed(
          &parser, type: "event_msg",
          payload: [
            "type": "token_count",
            "info": ["total_token_usage": usage(total, total / 5), "last_token_usage": usage(100, 20)],
          ], date: now.addingTimeInterval(Double(index - 3)))
      }
    }
    #expect(parser.records.count == 3)
    #expect(parser.records.map(\.inputTokens).reduce(0, +) == 300)
  }

  @Test("Collection loading credits a legacy turn when its modern observation has no tokens")
  func collectionCreditsLegacyWhenModernIsEmpty() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let timestamp = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 2)
    let timestampString = ISO8601DateFormatter().string(from: timestamp)
    let existing = usage(300_000, 20_000)
    let rows: [(String, [String: Any])] = [
      ("session_meta", ["id": "fixture"]),
      ("turn_context", ["turn_id": "turn"]),
      ("event_msg", ["type": "token_count", "info": ["total_token_usage": existing, "last_token_usage": existing]]),
      ("token_usage_record", ["response_id": "empty", "usage": usage(0, 0)]),
    ]
    var log = Data()
    for (type, payload) in rows {
      try log.append(
        JSONSerialization.data(withJSONObject: ["timestamp": timestampString, "type": type, "payload": payload]))
      log.append(10)
    }
    try log.write(to: directory.appending(path: "rollout-fixture.jsonl"))

    let result = await UsageAnalyticsLoader.loadForCats(
      roots: [directory], since: timestamp.addingTimeInterval(-60), now: timestamp)
    #expect(result.samples.map(\.tokens) == [320_000])
    #expect(result.status == nil)
  }

  @Test("A cached Codex file becomes creditable when its newest record arrives")
  func warmCollectionCacheRevisitsFutureRecord() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let timestamp = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 5)
    let row = try JSONSerialization.data(withJSONObject: [
      "type": "token_usage_record",
      "timestamp": ISO8601DateFormatter().string(from: timestamp),
      "payload": ["response_id": "warm-cache", "usage": usage(100, 20)],
    ])
    try row.write(to: directory.appending(path: "rollout-fixture.jsonl"))
    let since = timestamp.addingTimeInterval(-60)
    let before = await UsageAnalyticsLoader.loadForCats(
      roots: [directory], since: since, now: timestamp.addingTimeInterval(-1))
    #expect(before.samples.isEmpty)
    let after = await UsageAnalyticsLoader.loadForCats(roots: [directory], since: since, now: timestamp)
    #expect(after.samples.map(\.tokens) == [120])
  }

  private func usage(_ input: Int, _ output: Int) -> [String: Int] {
    ["input_tokens": input, "cached_input_tokens": 80, "output_tokens": output, "reasoning_output_tokens": 5]
  }

  private func legacy(_ parser: inout UsageAnalyticsParser, total: [String: Int], last: [String: Int]) throws {
    try feed(
      &parser, type: "event_msg",
      payload: ["type": "token_count", "info": ["total_token_usage": total, "last_token_usage": last]])
  }

  private func feed(_ parser: inout UsageAnalyticsParser, type: String, payload: [String: Any], date: Date? = nil)
    throws
  {
    let timestamp = ISO8601DateFormatter().string(from: date ?? now)
    parser.consume(
      try JSONSerialization.data(withJSONObject: ["timestamp": timestamp, "type": type, "payload": payload]))
  }
}

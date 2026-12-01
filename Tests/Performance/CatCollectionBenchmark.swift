import Foundation

let claudeUsageEnabledPreferenceKey = "app.usagebar.performance-fixture.claude"

@main
struct CatCollectionBenchmark {
  private static let fileCount = 100
  private static let recordsPerFile = 500
  private static let sampleTokens: Int64 = 2

  @MainActor
  static func main() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let logs = directory.appending(path: "logs", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let now = Date()
    let since = now.addingTimeInterval(-60)
    let timestamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-10))
    let appendedFile = try writeInitialLogs(to: logs, timestamp: timestamp)
    let store = CatCollectionStore(directory: directory.appending(path: "collection", directoryHint: .isDirectory))
    store.startOnFirstLaunch(at: since)
    let apply: @MainActor ([CatProvider: CatUsageBatch], Date) async -> Void = store.apply

    var lastTick = ProcessInfo.processInfo.systemUptime
    var maximumGap = 0.0
    let heartbeat = Task { @MainActor in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(2))
        let tick = ProcessInfo.processInfo.systemUptime
        maximumGap = max(maximumGap, tick - lastTick)
        lastTick = tick
      }
    }
    defer { heartbeat.cancel() }

    func measure(_ label: String, expectedRecords: Int) async throws {
      try await Task.sleep(for: .milliseconds(20))
      let startedAt = ProcessInfo.processInfo.systemUptime
      lastTick = startedAt
      maximumGap = 0

      let batch = await Task.detached(priority: .utility) {
        await UsageAnalyticsLoader.loadForCats(roots: [logs], since: since, now: now)
      }.value
      let loadedAt = ProcessInfo.processInfo.systemUptime
      precondition(batch.status == nil, "\(label): \(batch.status ?? "")")
      precondition(batch.samples.count == expectedRecords, "\(label): wrong number of samples")
      await apply([.codex: batch], now)
      let finishedAt = ProcessInfo.processInfo.systemUptime
      let maximumDelay = max(maximumGap, finishedAt - lastTick)

      let expectedTokens = Int64(expectedRecords) * sampleTokens
      precondition(store.error == nil, "\(label): \(store.error ?? "")")
      precondition(store.state.progress == expectedTokens, "\(label): wrong growth")
      precondition(store.state.coinRemainder == expectedTokens, "\(label): wrong coin progress")
      precondition(store.state.daily.reduce(0) { $0 + $1.tokens } == expectedTokens, "\(label): wrong daily total")
      print(
        String(
          format: "%@: total %.1f ms, load %.1f ms, longest main-actor heartbeat gap %.1f ms",
          label, (finishedAt - startedAt) * 1_000, (loadedAt - startedAt) * 1_000, maximumDelay * 1_000))
    }

    let initialRecords = fileCount * recordsPerFile
    try await measure("first 50,000 records", expectedRecords: initialRecords)
    try await measure("unchanged 50,000 records", expectedRecords: initialRecords)
    try appendLog(to: appendedFile, timestamp: timestamp)
    try await measure("append one record", expectedRecords: initialRecords + 1)
    print("Verified sample counts, growth, coin progress, and daily totals after all scans.")
  }

  private static func writeInitialLogs(to directory: URL, timestamp: String) throws -> URL {
    var lastFile = directory
    for fileIndex in 0..<fileCount {
      let session = "fixture-\(fileIndex)"
      lastFile = directory.appending(path: "\(session).jsonl")
      let records = (0..<recordsPerFile).map { record in
        usageLine(session: session, response: "record-\(record)", timestamp: timestamp)
      }
      let header = #"{"type":"session_meta","payload":{"id":"\#(session)"}}"#
      let body = ([header] + records).joined(separator: "\n") + "\n"
      try body.write(to: lastFile, atomically: true, encoding: .utf8)
    }
    return lastFile
  }

  private static func appendLog(to file: URL, timestamp: String) throws {
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    let entry = usageLine(session: "fixture-\(fileCount - 1)", response: "appended", timestamp: timestamp)
    try handle.write(contentsOf: Data((entry + "\n").utf8))
  }

  private static func usageLine(session: String, response: String, timestamp: String) -> String {
    let identity = "\(session)-\(response)"
    return """
      {"type":"token_usage_record","timestamp":"\(timestamp)","payload":\
      {"thread_id":"\(session)","turn_id":"\(identity)","response_id":"\(identity)",\
      "usage":{"input_tokens":1,"output_tokens":1}}}
      """
  }
}

import Foundation
import Testing

@testable import CodexUsageMenuBar

final class ClaudeStatusLineConnectionTests {
  private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
  private var settingsURL: URL { directory.appending(path: "settings.json") }
  private let appPath = "/Applications/Harmon's Apps/작업실 고양이.app/Contents/MacOS/CodexUsageMenuBar"

  init() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: directory) }

  private func connection(_ path: String? = nil) -> ClaudeStatusLineConnection {
    ClaudeStatusLineConnection(settingsURL: settingsURL, executable: URL(filePath: path ?? appPath))
  }

  private func write(_ text: String) throws { try Data(text.utf8).write(to: settingsURL) }
  private func text() throws -> String { String(decoding: try Data(contentsOf: settingsURL), as: UTF8.self) }
  private func command() throws -> String {
    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any]
    let statusLine = try #require(object?["statusLine"] as? [String: Any])
    return try #require(statusLine["command"] as? String)
  }

  @Test func connectingCreatesSettingsAndDisconnectingLeavesNoTrace() throws {
    #expect(connection().state() == .notConnected)
    try connection().connect()
    #expect(try command() == ClaudeUsageSnapshot.statusLineCommand(executable: URL(filePath: appPath)))
    #expect(connection().state() == .connected)

    let connected = try text()
    try connection().connect()
    #expect(try text() == connected)

    try connection().disconnect()
    #expect(try JSONSerialization.jsonObject(with: Data(text().utf8)) as? [String: String] == [:])
    #expect(connection().state() == .notConnected)
  }

  // 순서, 들여쓰기, 이스케이프까지 사용자가 쓴 그대로 남아야 한다.
  @Test(arguments: [
    "{\n    \"zeta\": 1.10,\n    \"env\": {\"A\": \"}, \\\"statusLine\\\": {\"},\n    \"alpha\": [\"\\u00e9\", {}]\n}\n",
    "{\"b\":true,\"a\":null}",
    "{\n\t\"model\": \"opus\"\n}",
  ])
  func otherSettingsSurviveByteForByte(original: String) throws {
    try write(original)
    try connection().connect()
    #expect(connection().state() == .connected)
    try connection().disconnect()
    #expect(try text() == original)
  }

  @Test func anExistingStatusLineIsWrappedAndRestoredWithItsOptions() throws {
    let original = """
      {
        "statusLine": {
          "command" : "python3 \\"$HOME/.claude/line.py\\" --compact # 내 상태줄",
          "padding" : 2,
          "type" : "command"
        },
        "model": "opus"
      }
      """
    try write(original)
    try connection().connect()
    #expect(try command().contains("\npython3 \"$HOME/.claude/line.py\" --compact # 내 상태줄\n"))
    #expect(try text().contains("\"padding\" : 2"))

    // 앱을 옮긴 뒤 다시 연결해도 원래 명령을 두 번 감싸지 않는다.
    let moved = connection("/Applications/작업실 고양이.app/Contents/MacOS/CodexUsageMenuBar")
    #expect(moved.state() == .needsUpdate)
    try moved.connect()
    #expect(moved.state() == .connected)
    #expect(try command().components(separatedBy: "--capture-claude-usage").count == 2)

    try moved.disconnect()
    #expect(try text() == original)
  }

  @Test(arguments: ["/bin/sh", "/bin/bash", "/bin/zsh"])
  func theWrappedCommandFeedsBothProgramsAndKeepsTheOriginalResult(shell: String) throws {
    let app = directory.appending(path: "it's app")
    let received = directory.appending(path: "received")
    try Data("#!/bin/sh\necho noise\necho noise >&2\n/bin/cat > '\(received.path)'\nexit 9\n".utf8).write(to: app)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
    try write(#"{"statusLine":{"type":"command","command":"/usr/bin/tr a-z A-Z; exit 3 # 끝"}}"#)
    try connection(app.path).connect()

    let input = #"{"model":"a\\b %s","text":"it's"}"#
    for appExists in [true, false] {
      if !appExists { try FileManager.default.removeItem(at: app) }
      let process = Process()
      let (stdin, stdout, stderr) = (Pipe(), Pipe(), Pipe())
      process.executableURL = URL(filePath: shell)
      process.arguments = ["-c", try command()]
      (process.standardInput, process.standardOutput, process.standardError) = (stdin, stdout, stderr)
      try process.run()
      stdin.fileHandleForWriting.write(Data(input.utf8))
      try stdin.fileHandleForWriting.close()
      let output = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      process.waitUntilExit()
      #expect(output == input.uppercased())
      #expect(process.terminationStatus == 3)
      #expect(stderr.fileHandleForReading.readDataToEndOfFile().isEmpty)
    }
    #expect(try String(contentsOf: received, encoding: .utf8) == input)
  }

  @Test(arguments: [
    ("{ // 주석\n}", ClaudeStatusLineConnection.Failure.unreadableSettings),
    ("[]", .unreadableSettings),
    ("", .unreadableSettings),
    (#"{"statusLine":{"type":"other","command":"x"}}"#, .unsupportedStatusLine),
    (#"{"statusLine":"x"}"#, .unsupportedStatusLine),
  ])
  func settingsItCannotUnderstandStayUntouched(
    original: String, failure: ClaudeStatusLineConnection.Failure
  ) throws {
    try write(original)
    #expect(throws: failure) { try connection().connect() }
    #expect(try text() == original)
  }

  @Test func temporaryAppLocationsAndMissingClaudeCodeAreRefused() throws {
    for path in ["/Volumes/작업실 고양이/a.app/x", "/private/var/folders/a/AppTranslocation/b/d/a.app/x"] {
      #expect(throws: ClaudeStatusLineConnection.Failure.appNotInstalled) { try connection(path).connect() }
    }
    #expect(!FileManager.default.fileExists(atPath: settingsURL.path))
    let missing = ClaudeStatusLineConnection(
      settingsURL: directory.appending(path: "none/settings.json"), executable: URL(filePath: appPath))
    #expect(throws: ClaudeStatusLineConnection.Failure.claudeCodeNotFound) { try missing.connect() }
  }

  @Test func aLinkedSettingsFileKeepsItsLinkAndPermissions() throws {
    let target = directory.appending(path: "dotfiles.json")
    try Data("{}".utf8).write(to: target)
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: target.path)
    try FileManager.default.createSymbolicLink(at: settingsURL, withDestinationURL: target)
    try connection().connect()
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: settingsURL.path) == target.path)
    let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o640)
    #expect(connection().state() == .connected)
  }

  @Test func aHandWrittenCommandForThisAppIsLeftAlone() throws {
    let plain = "/Applications/Cat.app/x"
    try write(#"{"statusLine":{"type":"command","command":"tee >(/Applications/Cat.app/x --capture-claude-usage)"}}"#)
    let before = try text()
    #expect(connection(plain).state() == .connectedManually)
    try connection(plain).connect()
    #expect(try text() == before)
  }
}

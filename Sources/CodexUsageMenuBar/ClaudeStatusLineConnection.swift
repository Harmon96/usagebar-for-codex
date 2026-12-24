import Foundation

// Claude Code 사용자 설정의 statusLine만 고쳐 사용량을 앱으로 전달받는다.
// 이미 쓰던 상태줄 명령은 감싸서 유지하고, 연결을 해제하면 원래 명령으로 되돌린다.
struct ClaudeStatusLineConnection {
  enum State: Equatable {
    case notConnected
    // 앱을 옮기거나 이름을 바꿔 설정에 남은 경로가 지금 실행 중인 앱과 다른 상태
    case needsUpdate
    case connected
    // 사용자가 직접 만든 명령에서 이 앱을 호출하는 상태
    case connectedManually
  }

  enum Failure: Error, Equatable {
    case claudeCodeNotFound
    case appNotInstalled
    case unreadableSettings
    case unsupportedStatusLine
    case writeFailed
  }

  let settingsURL: URL
  let executable: URL

  static var current: Self? {
    guard let executable = Bundle.main.executableURL else { return nil }
    let configured = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 }
    let directory =
      configured.map { URL(filePath: $0, directoryHint: .isDirectory) }
      ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude", directoryHint: .isDirectory)
    return Self(settingsURL: directory.appending(path: "settings.json"), executable: executable)
  }

  static func message(for error: Error) -> String {
    switch error as? Failure {
    case .claudeCodeNotFound:
      "Claude Code 설정 폴더를 찾지 못했습니다. Claude Code를 설치하고 한 번 실행한 뒤 다시 눌러 주세요."
    case .appNotInstalled:
      "앱을 응용 프로그램 폴더로 옮겨 다시 연 뒤 연결해 주세요."
    case .unreadableSettings:
      "Claude Code 설정 파일의 형식을 읽지 못해 아무것도 바꾸지 않았습니다."
    case .unsupportedStatusLine:
      "지금 쓰는 상태줄 설정은 자동으로 연결할 수 없습니다. 아래 ‘상태줄 직접 설정’을 확인해 주세요."
    case .writeFailed, nil:
      "Claude Code 설정 파일을 저장하지 못했습니다. 파일 권한을 확인해 주세요."
    }
  }

  func state() -> State {
    guard let settings = try? read(), let command = (settings.object["statusLine"] as? [String: Any])?["command"],
      let command = command as? String
    else { return .notConnected }
    if let managed = ManagedCommand(command) {
      return managed.capture == captureCommand ? .connected : .needsUpdate
    }
    let callsThisApp = command.contains("--capture-claude-usage") && command.contains(executable.path)
    return callsThisApp ? .connectedManually : .notConnected
  }

  func connect() throws {
    // DMG나 다운로드 폴더에서 바로 연 앱은 경로가 곧 사라지므로 설정에 남기지 않는다.
    let path = executable.path
    guard !path.hasPrefix("/Volumes/"), !path.contains("/AppTranslocation/") else { throw Failure.appNotInstalled }
    guard state() != .connectedManually else { return }

    let settings = try read()
    var statusLine: [String: Any] = ["type": "command"]
    var original: String?
    if let existing = settings.object["statusLine"] {
      guard let existing = existing as? [String: Any], existing["type"] as? String == "command",
        let command = existing["command"] as? String
      else { throw Failure.unsupportedStatusLine }
      statusLine = existing
      original = ManagedCommand(command).map(\.original) ?? command
    }
    statusLine["command"] = ManagedCommand(capture: captureCommand, original: original).text
    try write(statusLine, replacing: settings)
  }

  func disconnect() throws {
    let settings = try read()
    guard var statusLine = settings.object["statusLine"] as? [String: Any],
      let command = statusLine["command"] as? String, let managed = ManagedCommand(command)
    else { throw Failure.unsupportedStatusLine }
    if let original = managed.original {
      statusLine["command"] = original
      try write(statusLine, replacing: settings)
    } else {
      try write(nil, replacing: settings)
    }
  }

  private var captureCommand: String { ClaudeUsageSnapshot.statusLineCommand(executable: executable) }

  private struct Settings {
    let data: Data?
    let object: [String: Any]
  }

  private func read() throws -> Settings {
    var isDirectory: ObjCBool = false
    let directory = settingsURL.deletingLastPathComponent().path
    guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue else {
      throw Failure.claudeCodeNotFound
    }
    guard FileManager.default.fileExists(atPath: settingsURL.path) else { return Settings(data: nil, object: [:]) }
    guard let data = try? Data(contentsOf: settingsURL),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { throw Failure.unreadableSettings }
    return Settings(data: data, object: object)
  }

  private func write(_ statusLine: [String: Any]?, replacing settings: Settings) throws {
    let updated = try JSONMemberEditor.set("statusLine", to: statusLine, in: settings.data ?? Data("{}\n".utf8))
    var expected = settings.object
    expected["statusLine"] = statusLine
    guard let result = try? JSONSerialization.jsonObject(with: updated) as? [String: Any],
      NSDictionary(dictionary: result).isEqual(to: expected)
    else { throw Failure.unreadableSettings }

    // dotfiles 저장소로 연결한 심볼릭 링크는 링크 대신 원본 파일을 고친다.
    let destination = settingsURL.resolvingSymlinksInPath()
    let permissions = try? FileManager.default.attributesOfItem(atPath: destination.path)[.posixPermissions]
    do {
      try updated.write(to: destination, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: permissions ?? 0o600], ofItemAtPath: destination.path)
    } catch {
      throw Failure.writeFailed
    }
  }
}

// 앱이 설정에 쓰는 명령. 원래 명령을 그대로 품고 있어 별도 백업 없이 되돌릴 수 있다.
private struct ManagedCommand {
  let capture: String
  let original: String?

  private static let prefix = #"workshop_cat_input=$(cat); printf '%s' "$workshop_cat_input" | "#
  private static let separator = " >/dev/null 2>&1; printf '%s' \"$workshop_cat_input\" | (\n"
  private static let suffix = "\n)"

  init(capture: String, original: String?) {
    self.capture = capture
    self.original = original
  }

  init?(_ command: String) {
    if Self.isCapture(command) {
      self.init(capture: command, original: nil)
      return
    }
    guard command.hasPrefix(Self.prefix), command.hasSuffix(Self.suffix) else { return nil }
    let body = command.dropFirst(Self.prefix.count).dropLast(Self.suffix.count)
    guard let separator = body.range(of: Self.separator) else { return nil }
    let capture = String(body[..<separator.lowerBound])
    guard Self.isCapture(capture) else { return nil }
    self.init(capture: capture, original: String(body[separator.upperBound...]))
  }

  var text: String {
    guard let original else { return capture }
    return Self.prefix + capture + Self.separator + original + Self.suffix
  }

  private static func isCapture(_ command: String) -> Bool {
    command.wholeMatch(of: /'(?:[^']|'\\'')*' --capture-claude-usage/) != nil
  }
}

// 최상위 항목 하나만 바꾸고 나머지 글자, 순서, 들여쓰기는 그대로 둔다.
enum JSONMemberEditor {
  private struct Member {
    let key: String
    let start: Int
    let valueStart: Int
    let end: Int
  }

  static func set(_ key: String, to value: [String: Any]?, in data: Data) throws -> Data {
    let bytes = [UInt8](data)
    let (open, members) = try scan(bytes)
    let matches = members.indices.filter { members[$0].key == key }
    guard matches.count < 2 else { throw ClaudeStatusLineConnection.Failure.unreadableSettings }

    let indent = members.first.map { String(decoding: bytes[(open + 1)..<$0.start], as: UTF8.self) } ?? "\n  "
    let encoded = try value.map { try encode($0, indent: indent) }
    var result = bytes
    if let index = matches.first {
      let member = members[index]
      if let encoded {
        result.replaceSubrange(member.valueStart..<member.end, with: encoded.utf8)
      } else if index + 1 < members.count {
        result.removeSubrange(member.start..<members[index + 1].start)
      } else if index > 0 {
        result.removeSubrange(members[index - 1].end..<member.end)
      } else {
        result.removeSubrange((open + 1)..<member.end)
      }
    } else if let encoded {
      let ending = members.isEmpty ? "\n" : ","
      result.insert(contentsOf: "\(indent)\"\(key)\": \(encoded)\(ending)".utf8, at: open + 1)
    }
    return Data(result)
  }

  private static func encode(_ value: [String: Any], indent: String) throws -> String {
    let data = try JSONSerialization.data(
      withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    let lineBreak = indent.lastIndex(of: "\n").map { String(indent[$0...]) } ?? "\n"
    return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\n", with: lineBreak)
  }

  private static func scan(_ bytes: [UInt8]) throws -> (open: Int, members: [Member]) {
    let failure = ClaudeStatusLineConnection.Failure.unreadableSettings
    var index = 0

    func skipSpaces() {
      while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
    }
    func skipString() throws {
      index += 1
      while index < bytes.count, bytes[index] != UInt8(ascii: "\"") {
        index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
      }
      guard index < bytes.count else { throw failure }
      index += 1
    }
    func skipValue() throws {
      var depth = 0
      while index < bytes.count {
        switch bytes[index] {
        case UInt8(ascii: "\""):
          try skipString()
          if depth == 0 { return }
          continue
        case UInt8(ascii: "{"), UInt8(ascii: "["):
          depth += 1
        case UInt8(ascii: "}"), UInt8(ascii: "]"):
          if depth == 0 { return }
          depth -= 1
          if depth == 0 {
            index += 1
            return
          }
        case UInt8(ascii: ","), 0x20, 0x09, 0x0A, 0x0D:
          if depth == 0 { return }
        default: break
        }
        index += 1
      }
      throw failure
    }

    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { index = 3 }
    skipSpaces()
    guard index < bytes.count, bytes[index] == UInt8(ascii: "{") else { throw failure }
    let open = index
    index += 1
    var members: [Member] = []
    while true {
      skipSpaces()
      guard index < bytes.count else { throw failure }
      if bytes[index] == UInt8(ascii: "}") { return (open, members) }
      if bytes[index] == UInt8(ascii: ",") {
        index += 1
        continue
      }
      guard bytes[index] == UInt8(ascii: "\"") else { throw failure }
      let start = index
      try skipString()
      let key = try JSONDecoder().decode(String.self, from: Data(bytes[start..<index]))
      skipSpaces()
      guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else { throw failure }
      index += 1
      skipSpaces()
      let valueStart = index
      try skipValue()
      members.append(Member(key: key, start: start, valueStart: valueStart, end: index))
    }
  }
}

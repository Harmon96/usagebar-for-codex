import Foundation
import Security

// Claude Code가 저장한 로그인 토큰으로 사용량을 직접 조회한다.
// 토큰은 메모리에서만 사용하며 파일이나 로그에 남기지 않는다.
// 이 엔드포인트는 공식 문서가 없으므로 실패하면 마지막 정상 값을 유지한다.
enum ClaudeOAuthUsage {
  enum Failure: Error, Equatable {
    case credentialsUnavailable
    case keychainAccessRequired
    case http(Int)
    case malformedResponse
  }

  static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
  static let keychainService = "Claude Code-credentials"

  private struct Credentials: Decodable {
    struct OAuth: Decodable { let accessToken: String }
    let claudeAiOauth: OAuth?
  }

  private struct Response: Decodable {
    struct Window: Decodable {
      let utilization: Double
      let resetsAt: String
    }
    let fiveHour: Window?
    let sevenDay: Window?
  }

  static func message(for error: Error) -> String {
    switch error as? Failure {
    case .credentialsUnavailable:
      return "Claude Code 로그인 정보를 찾지 못했습니다. Claude Code에 로그인한 뒤 다시 시도하세요."
    case .keychainAccessRequired:
      return "Claude 자동 조회에 키체인 접근 권한이 필요합니다."
    case .http(let code) where code == 401 || code == 403:
      return "Claude 로그인이 만료되었거나 권한이 없습니다. Claude Code를 한 번 실행해 주세요."
    case .http(let code):
      return "사용량 조회가 HTTP \(code)로 실패했습니다. 마지막 값을 표시합니다."
    case .malformedResponse:
      return "사용량 응답 형식을 읽지 못했습니다. 마지막 값을 표시합니다."
    case nil:
      return "사용량을 가져오지 못했습니다. 네트워크 연결을 확인하세요."
    }
  }

  static func fetch(now: Date = .now, allowKeychainPrompt: Bool = false) async throws -> ClaudeUsageSnapshot {
    let token = try await readAccessToken(allowPrompt: allowKeychainPrompt)
    try Task.checkCancellation()
    var request = URLRequest(url: endpoint, timeoutInterval: 15)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw Failure.malformedResponse }
    guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
    guard let snapshot = try snapshot(from: data, receivedAt: now) else {
      throw Failure.malformedResponse
    }
    return snapshot
  }

  static func snapshot(from data: Data, receivedAt: Date) throws -> ClaudeUsageSnapshot? {
    let response: Response
    do {
      let decoder = JSONDecoder()
      decoder.keyDecodingStrategy = .convertFromSnakeCase
      response = try decoder.decode(Response.self, from: data)
    } catch {
      throw Failure.malformedResponse
    }
    return ClaudeUsageSnapshot(
      fiveHour: try response.fiveHour.map(window),
      sevenDay: try response.sevenDay.map(window),
      receivedAt: receivedAt
    ).active(at: receivedAt)
  }

  private static func window(_ raw: Response.Window) throws -> ClaudeUsageSnapshot.Window {
    guard let reset = parseDate(raw.resetsAt) else { throw Failure.malformedResponse }
    return .init(usedPercentage: raw.utilization, resetsAt: reset.timeIntervalSince1970)
  }

  private static func parseDate(_ text: String) -> Date? {
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    if let date = plain.date(from: text) { return date }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text)
  }

  // Claude Code가 토큰을 갱신하면 다른 앱에 준 키체인 허용은 사라지고 Apple 도구의 권한만 남는다.
  // 그래서 Claude Code와 같은 /usr/bin/security로 읽는다.
  private static func readAccessToken(allowPrompt: Bool) async throws -> String {
    try Task.checkCancellation()
    // 잠긴 키체인을 읽으면 macOS가 암호 창을 띄우므로 자동 조회에서는 읽지 않는다.
    guard allowPrompt || defaultKeychainIsUnlocked() else { throw Failure.keychainAccessRequired }
    let result = try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        continuation.resume(with: Result { try runSecurityTool(timeout: allowPrompt ? 120 : 10) })
      }
    }
    return try accessToken(exitStatus: result.exitStatus, output: result.output)
  }

  private static func defaultKeychainIsUnlocked() -> Bool {
    var status = SecKeychainStatus()
    return SecKeychainGetStatus(nil, &status) == errSecSuccess && status & kSecUnlockStateStatus != 0
  }

  private static func runSecurityTool(timeout: TimeInterval) throws -> (exitStatus: Int32, output: Data) {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    process.arguments = ["find-generic-password", "-s", keychainService, "-w"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let timeoutTask = DispatchWorkItem { process.terminate() }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutTask)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    timeoutTask.cancel()
    return (process.terminationStatus, data)
  }

  static func accessToken(exitStatus: Int32, output: Data) throws -> String {
    // security는 errSecItemNotFound(-25300)의 하위 8비트인 44로 종료한다.
    if exitStatus == 44 { throw Failure.credentialsUnavailable }
    guard exitStatus == 0 else { throw Failure.keychainAccessRequired }
    let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    // 값에 ASCII가 아닌 문자가 있으면 security는 16진수로 출력한다.
    let json = hexDecoded(text) ?? Data(text.utf8)
    guard let credentials = try? JSONDecoder().decode(Credentials.self, from: json),
      let token = credentials.claudeAiOauth?.accessToken, !token.isEmpty
    else { throw Failure.credentialsUnavailable }
    return token
  }

  private static func hexDecoded(_ text: String) -> Data? {
    let digits = text.utf8.compactMap { Character(UnicodeScalar($0)).hexDigitValue }
    guard !digits.isEmpty, digits.count == text.utf8.count, digits.count.isMultiple(of: 2) else { return nil }
    return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0] << 4 | digits[$0 + 1]) })
  }
}

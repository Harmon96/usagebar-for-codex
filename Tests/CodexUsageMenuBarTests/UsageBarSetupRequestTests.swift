import Foundation
import Testing

@testable import CodexUsageMenuBar

struct UsageBarSetupRequestTests {
  @Test func copiedRequestIncludesCurrentAppCommandAndKeepsAuthenticationLocal() throws {
    let executable = URL(fileURLWithPath: #"/Applications/Harmon's "Usage Bar".app/Contents/MacOS/CodexUsageMenuBar"#)
    let request = try UsageBarSetupRequest.text(executable: executable)
    let start = try #require(request.range(of: "\n{\n"))
    let end = try #require(request.range(of: "\n}\n", range: start.upperBound..<request.endIndex))
    let settings = try JSONDecoder().decode(
      [String: [String: String]].self, from: Data(request[start.lowerBound..<end.upperBound].utf8))

    #expect(settings["statusLine"]?["type"] == "command")
    #expect(settings["statusLine"]?["command"] == ClaudeUsageSnapshot.statusLineCommand(executable: executable))
    #expect(request.contains("codex login status"))
    #expect(request.contains("인증 정보 입력은 제가 터미널에서 직접"))
    #expect(request.contains("다른 설정을 그대로 보존"))
    #expect(request.contains("기존 명령의 출력이 상태줄에 표시"))
    #expect(request.contains("현재 앱 경로로 갱신"))
  }
}

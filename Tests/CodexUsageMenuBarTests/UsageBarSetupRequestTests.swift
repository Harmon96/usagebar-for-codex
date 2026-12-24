import Foundation
import Testing

@testable import CodexUsageMenuBar

struct UsageBarSetupRequestTests {
  @Test func copiedRequestIncludesCurrentAppCommandAndKeepsAuthenticationLocal() throws {
    let executable = URL(
      fileURLWithPath: #"/Applications/Harmon's "Apps"/작업실 고양이.app/Contents/MacOS/CodexUsageMenuBar"#)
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

  @Test func copiedRequestChecksAuthenticationAndUsesTheActiveClaudeSettings() throws {
    let executable = URL(fileURLWithPath: "/Applications/작업실 고양이.app/Contents/MacOS/CodexUsageMenuBar")
    let request = try UsageBarSetupRequest.text(executable: executable)

    #expect(request.hasPrefix("이 Mac에 설치한 작업실 고양이에 AI 도구를 연결해 주세요."))
    #expect(request.contains("계정 한도를 조회하려면 ChatGPT 계정 로그인이 필요합니다"))
    #expect(request.contains("API 키 로그인 상태"))
    #expect(request.contains("`/status`의 `Setting sources`"))
    #expect(request.contains("‘Claude Code 연결하기’를 누르게"))
    #expect(request.contains("`CLAUDE_CONFIG_DIR`"))
    #expect(request.contains("조직 관리 설정, `--settings`, 프로젝트 로컬 설정, 프로젝트 공유 설정, 사용자 설정"))
    #expect(request.contains("관리자에게 문의"))
    #expect(request.contains("공유 설정이나 세션 실행 옵션을 바꿔야 하면 편집 범위를 먼저 확인"))
    #expect(request.contains("‘연결 확인 시작’을 누른 뒤 Claude Code에서 응답"))
    #expect(request.contains("‘수신 확인됨’이 표시되고 마지막 수신 시각이 갱신"))
  }
}

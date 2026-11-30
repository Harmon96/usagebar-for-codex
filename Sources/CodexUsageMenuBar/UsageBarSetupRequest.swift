import Foundation

enum UsageBarSetupRequest {
  static func text(executable: URL) throws -> String {
    let claudeSettings = try ClaudeUsageSnapshot.statusLineSettings(executable: executable)
    return """
      이 Mac에 설치한 UsageBar에 AI 도구를 연결해 주세요. 먼저 Codex와 Claude Code 중 제가 쓰려는 도구를 확인한 뒤 선택한 도구만 연결해 주세요. 설치나 로그인이 필요하면 공식 절차를 안내해 주세요. 로그인과 인증 정보 입력은 제가 터미널에서 직접 하겠습니다.

      Codex
      - `command -v codex`와 `codex login status`로 CLI 설치와 로그인 여부를 확인해 주세요.
      - 로그인한 뒤 UsageBar의 ‘도구 연결 안내’에서 ‘새로고침’을 누르게 해 주세요. 앱에서 CLI를 찾지 못하면 `command -v codex`로 확인한 전체 경로를 ‘CLI 경로 직접 지정’에 붙여넣고 ‘경로 적용’을 누르게 해 주세요.

      Claude Code
      - `command -v claude`로 CLI 설치 여부를 먼저 확인해 주세요.
      - 아래 JSON의 `statusLine`은 지금 실행 중인 UsageBar 경로를 사용합니다. `~/.claude/settings.json`을 로컬에서 확인해 `statusLine`만 연결하고 다른 설정을 그대로 보존해 주세요. 설정 원문과 인증 정보는 로컬에서만 다뤄 주세요.
      - 상태줄이 이미 UsageBar의 `--capture-claude-usage`만 호출한다면 현재 앱 경로로 갱신해 주세요. UsageBar가 기존 래퍼에 연결되어 있다면 래퍼의 UsageBar 경로만 확인해 주세요.
      - 다른 `statusLine.command`를 쓰고 있다면 그 명령 문자열과 실행기, 인자, `statusLine`의 다른 필드를 보존하세요. 래퍼에서 같은 표준 입력을 UsageBar와 기존 명령 각각에 전달하고 기존 명령의 출력이 상태줄에 표시되게 해 주세요. 기존 래퍼가 있으면 중복 연결을 피하고, 설정 형식이 예상과 다르면 편집하기 전에 알려 주세요.
      - JSON 문법을 검증한 뒤 UsageBar에서 ‘Claude 사용량 켜기’를 누르고 Claude Code에서 응답을 한 번 받은 다음 ‘연결 확인’을 누르라고 안내해 주세요.

      \(claudeSettings)

      마지막에 연결한 도구와 제가 확인할 화면만 알려 주세요.
      """
  }
}

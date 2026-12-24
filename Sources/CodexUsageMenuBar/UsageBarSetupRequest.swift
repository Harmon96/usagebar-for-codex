import Foundation

enum UsageBarSetupRequest {
  static func text(executable: URL) throws -> String {
    let claudeSettings = try ClaudeUsageSnapshot.statusLineSettings(executable: executable)
    return """
      이 Mac에 설치한 \(AppIdentity.displayName)에 AI 도구를 연결해 주세요. 먼저 Codex와 Claude Code 중 제가 쓰려는 도구를 확인한 뒤 선택한 도구만 연결해 주세요. 설치나 로그인이 필요하면 공식 절차를 안내해 주세요. 로그인과 인증 정보 입력은 제가 터미널에서 직접 하겠습니다.

      Codex
      - `command -v codex`와 `codex login status`로 CLI 설치와 로그인 방식을 확인해 주세요. 계정 한도를 조회하려면 ChatGPT 계정 로그인이 필요합니다. API 키 로그인 상태라면 제가 ChatGPT 계정으로 로그인할 수 있게 안내해 주세요.
      - 로그인한 뒤 ‘도구 연결 안내’에서 ‘새로고침’을 누르게 해 주세요. 앱에서 CLI를 찾지 못하면 `command -v codex`로 확인한 전체 경로를 ‘CLI 경로 직접 지정’에 붙여넣고 ‘경로 적용’을 누르게 해 주세요.

      Claude Code
      - `command -v claude`로 CLI 설치를 확인한 뒤, 앱의 ‘도구 연결 안내’에서 ‘Claude Code 연결하기’를 누르게 해 주세요. 앱이 사용자 설정의 `statusLine`을 연결하고 기존 상태줄 명령을 유지합니다. 그다음 터미널의 Claude Code에서 응답을 한 번 받게 해 주세요. ‘수신 확인됨’이 표시되면 아래 직접 설정은 건너뛰세요.
      - 자동 연결이 실패하거나 값이 들어오지 않을 때만 직접 설정을 진행하세요. 제가 실제로 쓰는 프로젝트와 실행 방식으로 Claude Code를 열고 `/status`의 `Setting sources`를 확인하도록 안내해 주세요.
      - 사용자 설정은 기본 `~/.claude/settings.json`을 쓰지만, 실제 실행에 `CLAUDE_CONFIG_DIR`이 지정되면 그 폴더의 `settings.json`을 확인하세요. 적용 순서는 조직 관리 설정, `--settings`, 프로젝트 로컬 설정, 프로젝트 공유 설정, 사용자 설정입니다.
      - 위 범위에서 적용 중인 `statusLine`을 먼저 찾으세요. 조직 정책이 상태줄을 지정하거나 차단하면 관리자에게 문의하도록 안내해 주세요. 공유 설정이나 세션 실행 옵션을 바꿔야 하면 편집 범위를 먼저 확인해 주세요.
      - 아래 JSON의 `statusLine`은 지금 실행 중인 앱 경로를 사용합니다. 적용할 설정에서 `statusLine`만 연결하고 다른 설정을 그대로 보존해 주세요. 설정 원문과 인증 정보는 로컬에서만 다뤄 주세요.
      - 상태줄이 이미 작업실 고양이의 `--capture-claude-usage`만 호출한다면 현재 앱 경로로 갱신해 주세요. 기존 래퍼가 이 앱을 호출한다면 해당 명령의 앱 경로를 확인해 주세요.
      - 다른 `statusLine.command`를 쓰고 있다면 그 명령 문자열과 실행기, 인자, `statusLine`의 다른 필드를 보존하세요. 래퍼에서 같은 표준 입력을 앱과 기존 명령 각각에 전달하고 기존 명령의 출력이 상태줄에 표시되게 해 주세요. 기존 래퍼가 있으면 중복 연결을 피하고, 설정 형식이 예상과 다르면 편집하기 전에 알려 주세요.
      - JSON 문법을 검증하고 Claude Code에서 `/status`로 설정이 로드됐는지 확인해 주세요. 앱에서 ‘연결 확인 시작’을 누른 뒤 Claude Code에서 응답을 한 번 받게 해 주세요. ‘수신 확인됨’이 표시되고 마지막 수신 시각이 갱신됐는지 확인해 주세요.

      \(claudeSettings)

      마지막에 연결한 도구와 제가 확인할 화면만 알려 주세요.
      """
  }
}

# UsageBar

[![CI](https://github.com/Harmon96/usagebar-for-codex/actions/workflows/ci.yml/badge.svg)](https://github.com/Harmon96/usagebar-for-codex/actions/workflows/ci.yml)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white)
[![MIT License](https://img.shields.io/github/license/Harmon96/usagebar-for-codex)](./LICENSE)

Codex나 Claude Code를 얼마나 더 쓸 수 있는지 Mac 메뉴바에서 확인하세요. 평소처럼 코딩하면 새로 쓴 토큰으로 바탕화면 고양이가 자랍니다. 도감에는 102종의 고양이가 있습니다.

**macOS 15 이상 · Apple Silicon과 Intel 공용 · Apple 미공증 공개 프리뷰**

[**최신 프리뷰 다운로드 (v1.0.0-preview.2)**](https://github.com/Harmon96/usagebar-for-codex/releases/download/v1.0.0-preview.2/UsageBar.dmg) · [릴리스 노트](https://github.com/Harmon96/usagebar-for-codex/releases/tag/v1.0.0-preview.2) · [모든 릴리스](https://github.com/Harmon96/usagebar-for-codex/releases)

## 처음 시작하기

1. 위 **최신 프리뷰 다운로드**를 눌러 `UsageBar.dmg`를 받으세요. GitHub의 **Releases**에서 찾으려면 가장 최근 **Pre-release**의 **Assets**를 여세요.
2. DMG를 열고 **UsageBar**를 옆의 **Applications(응용 프로그램)** 폴더로 드래그하세요.
3. Finder의 **응용 프로그램**에서 **UsageBar**를 여세요. 화면 오른쪽 위 메뉴바에서 UsageBar 아이콘을 누르면 **홈**에 상자가 보입니다. 고양이 수집은 첫 실행부터 켜져 있습니다.
4. 홈의 **Codex·Claude Code 연결 안내**에서 평소 쓰는 도구를 연결하세요. [직접 연결하기](#ai-도구-연결) · [에이전트에 설치 맡기기](#에이전트에-설치-맡기기)

**처음 열 때 macOS가 차단하나요?** 이 프리뷰는 Apple 공증을 받지 않아 Gatekeeper가 개발자를 확인할 수 없다는 경고를 표시할 수 있습니다. 이 저장소에서 받은 파일인지 확인하고 실행을 원하면 **시스템 설정 → 개인정보 보호 및 보안**에서 해당 앱의 **그래도 열기**를 선택하세요. [Apple의 macOS 앱 실행 안내](https://support.apple.com/ko-kr/102445)

<details>
<summary>받은 파일 확인하기 · 기존 버전 업데이트하기</summary>

[프리뷰 릴리스의 Assets](https://github.com/Harmon96/usagebar-for-codex/releases/tag/v1.0.0-preview.2)에서 `UsageBar.dmg.sha256`을 DMG와 같은 폴더에 받으세요. 터미널에서 그 폴더로 이동해 아래 명령을 실행하면 파일이 일치할 때 `UsageBar.dmg: OK`가 표시됩니다.

```sh
shasum -a 256 -c UsageBar.dmg.sha256
```

업데이트할 때는 실행 중인 UsageBar를 종료하고 새 DMG에서 **응용 프로그램**에 있는 앱을 교체하세요. 고양이와 성장 기록은 Mac의 Application Support에, 메뉴바 설정은 macOS 사용자 설정에 보관됩니다.

</details>

<p>
  <img src="./docs/screenshots/collection-home.png" width="250" alt="매일 쌓인 토큰으로 고등어 고양이를 키우는 UsageBar 홈 화면">
  <img src="./docs/screenshots/collection-catalog.png" width="250" alt="고양이 종류별 수집 현황과 고양이 카드가 있는 도감">
</p>

샘플 기록으로 본 홈과 도감입니다. [바탕화면에서 움직이는 고양이 보기](#바탕화면-고양이)

### 에이전트에 설치 맡기기

UsageBar를 사용할 Mac에서 Codex나 Claude Code를 열고 아래 요청을 그대로 붙여넣으세요.

```text
이 Mac에 UsageBar 공개 프리뷰를 설치하고 제가 쓰는 도구를 연결해 주세요.
공식 저장소는 https://github.com/Harmon96/usagebar-for-codex 입니다.

1. macOS 15 이상인지 확인해 주세요. 저장소의 Releases에서 가장 최근에 공개된 Pre-release를 찾아
   같은 릴리스의 UsageBar.dmg와 UsageBar.dmg.sha256을 받아 주세요.
   두 파일이 있는 폴더에서 shasum -a 256 -c UsageBar.dmg.sha256 결과가 OK일 때 설치해 주세요.
2. 기존 UsageBar가 실행 중이면 종료한 뒤, DMG의 UsageBar.app을 응용 프로그램에 복사해 열어 주세요.
   업데이트라면 고양이 기록과 설정을 보존해 주세요. 미공증 앱이라 macOS가 차단하면 제가 직접 확인하겠습니다.
3. 제가 쓸 도구를 확인해 주세요. Codex는 codex login status로 ChatGPT 계정 로그인 여부를 확인하고,
   앱의 ‘도구 연결 안내’에서 ‘새로고침’을 누른 뒤 잔여율이 보이는지 확인해 주세요.
   앱이 CLI를 찾지 못하면 command -v codex로 확인한 경로를 ‘CLI 경로 직접 지정’에서 적용해 주세요.
4. Claude Code를 쓴다면 ‘Claude 사용량 켜기’를 누르고, 실제 세션의 /status에서 설정 출처를 확인해 주세요.
   ‘상태줄 설정 복사’의 명령을 적용할 때 기존 상태줄과 옵션은 유지해 주세요. 조직 정책이 관리하는 설정이면 알려 주세요.
   ‘연결 확인 시작’을 누른 뒤 Claude Code에서 응답을 한 번 받고 ‘수신 확인됨’이 뜨는지 확인해 주세요.
5. 로그인과 인증 정보 입력은 제가 직접 하겠습니다. 마지막에 설치한 버전과 연결 결과를 알려 주세요.
```

### AI 도구 연결

연결 안내는 홈의 **Codex·Claude Code 연결 안내** 또는 수집 창 오른쪽 위의 **?** 버튼에서 다시 열 수 있습니다.

설치를 마친 뒤 연결만 맡기려면 앱의 **연결 요청 복사**를 누르고 같은 Mac에서 실행 중인 코딩 에이전트에 붙여넣으세요. 요청문에 현재 실행 중인 UsageBar의 경로가 포함됩니다.

- **Codex**는 ChatGPT 계정으로 로그인한 뒤 **새로고침**을 눌러 잔여율을 확인하세요. API 키로 로그인한 상태라면 터미널에서 `codex login`으로 ChatGPT 계정을 연결하세요. 앱이 CLI를 찾지 못하면 연결 안내에서 실행 파일 경로를 지정하세요. [Codex 설치 안내](https://github.com/openai/codex#quickstart) · [경로 지정 방법](#codex-cli를-찾을-수-없음)
- **Claude Code**는 **Claude 사용량 켜기 → 상태줄 설정 복사**를 누르고 Claude Code 설정에 추가하세요. UsageBar에서 **연결 확인 시작**을 누른 뒤 Claude Code에서 응답을 한 번 받으세요. [Claude Code 연결 순서](#claude-code-사용량-추가)
- **다른 도구**를 쓴다면 **설정 → 추적할 도구**에서 고르세요. 도구를 켠 뒤 새로 쌓인 로컬 토큰부터 고양이 성장에 반영됩니다.

<img src="./docs/screenshots/getting-started.png" width="400" alt="연결 요청을 복사하고 Codex와 Claude Code의 상태를 확인하는 도구 연결 안내 창">

샘플 연결 상태를 표시한 화면입니다.

첫 고양이는 **보통** 속도에서 새로 기록된 토큰이 50만 개에 도달하면 만날 수 있습니다. 평소처럼 사용하다가 **홈**에서 상자 아래 진행률을 확인하세요. [고양이 수집](#고양이-수집)

진행률이 그대로이거나 사용량이 비어 있으면 사용 중인 도구의 확인 순서를 따라가세요. [문제 해결](#문제-해결)

Mac을 켤 때 UsageBar를 함께 열려면 **사용량 → Codex 한도 → 로그인 시 자동 실행**을 켭니다. macOS가 승인을 요청하면 **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램**에서 확인합니다. [Apple 로그인 항목 안내](https://support.apple.com/ko-kr/guide/mac-help/-mtusr003/mac)

> UsageBar는 OpenAI 또는 Anthropic의 공식 제품이 아닙니다. OpenAI, Codex, Anthropic, Claude는 각 권리자의 상표입니다.

## 주요 기능

### Codex

- 주간 잔여율을 우선 표시하고, 주간 창이 없으면 5시간 등 응답에 있는 기간으로 전환
- 선택된 기간의 잔여율을 `게이지 + %`, `게이지만`, `%만` 중 하나로 표시
- Adaptive 또는 1·2·5·15분 간격 자동 갱신
- 메뉴바를 열거나 Mac이 잠자기에서 복귀했을 때 오래된 값 재검증
- 조회 실패 시 마지막 정상 값을 유지하고 stale 상태, 오류 원인과 단계적 재시도 제공
- 선택된 기간의 리셋 시각, 소비 속도, 리셋 크레딧, 플랜 및 CLI 버전 표시
- 모델별로 가장 많이 소진된 제한의 기간과 잔여율 표시
- 최초 조회 전에는 `확인 중`, 정상 값 없이 조회에 실패하면 `조회 실패` 표시
- 라이트/다크 모드와 디스플레이 구성 변경에 맞춰 메뉴바 게이지 다시 렌더링

### Claude Code

- **Claude 사용량 표시**를 켜면 메뉴바에 별도 항목 추가
- 메뉴바에는 주간 잔여율을 표시하고, 주간 값이 없으면 5시간 잔여율 표시
- 상세 메뉴에서 두 기간의 잔여율·리셋 시각과 마지막 수신 시각 표시

## 고양이 수집

성장 속도가 **보통**일 때 추적 중인 도구에서 50만 토큰을 쓰면 상자에서 새끼 고양이를 만납니다. 이후 200만 토큰을 더 쓰면 성묘가 되고, 500만 토큰을 더 쓰면 정착합니다. 정착한 고양이는 도감에 남고 다음 상자가 나타납니다.

도감에는 생활 고양이 12종, 실제 품종 82종, 판타지 고양이 8종이 있습니다. 도감 상세에서 고른 대표 고양이는 메뉴바와 바탕화면에 표시됩니다. [TICA 2026년 6월 Championship 품종 목록](https://tica.org/wp-content/uploads/2026/06/Standing-Rules-Version-C-3-June-2026.pdf)

- **사용량**에서 Codex 한도와 추적 도구별 합계, 활동 달력, 회고를 볼 수 있습니다.
- **가방과 상점**에서는 100만 토큰마다 쌓이는 코인으로 간식, 장난감, 반짝 부적, 등급별 상자를 구입하고 사용할 수 있습니다.
- **설정**에서 성장 속도, 상점 가격, 메뉴바 표시, 추적할 도구와 추가 폴더를 고릅니다. 수집을 쉬려면 **수집 끄기**를 누르세요. 다시 실행해도 꺼진 상태를 기억합니다.
- **설정 → 수집 저장**에서 백업, 내보내기, 복원을 할 수 있습니다. 수집 기록은 `~/Library/Application Support/app.usagebar.menubar/cats/` 아래에 저장되며 백업에는 성장, 도감, 코인, 가방과 중복 적립 방지 기록이 함께 들어갑니다.

추적 도구는 Codex, Claude Code, Gemini CLI, Antigravity, OpenCode, Hermes Agent, Cursor, Grok Build CLI, Copilot CLI, Kiro CLI, Pi Agent, omp, omo, Aside, Kimi Code, Devin CLI입니다. Cursor는 로컬에 남은 토큰만 집계하며 Kiro는 로컬 기록의 바이트 길이로 추정합니다. Codex와 Claude Code의 5시간·주간 한도 보상에는 기존 app-server와 상태줄을 사용합니다. 고양이 카탈로그와 픽셀 그림은 앱에 포함되며 도감은 오프라인에서도 열립니다.

Hermes Agent는 세션별 누적 사용량을 저장합니다. 추적을 켜기 전에 열었던 세션은 첫 조회 때의 누적 토큰을 기준으로 이후 늘어난 양을 성장과 코인에 반영합니다. 비용은 추적을 켠 뒤 새로 열린 세션부터 집계합니다. [Hermes 세션 저장 방식](https://hermes-agent.nousresearch.com/docs/developer-guide/session-storage)

### 바탕화면 고양이

**설정 → 바탕화면 고양이 표시**를 누르면 고양이를 화면에 띄울 수 있습니다. 첫 고양이를 만나기 전에는 상자가 보입니다. 고양이는 현재 화면을 돌아다니다가 그루밍하거나 뒹굴고, 가끔 나비를 쫓습니다.

| 조작 | 고양이 반응 |
| --- | --- |
| 포인터 올리기 | 하던 동작을 이어가면서 이름을 보여줍니다. |
| 클릭 | 눈을 감고 하트를 띄웁니다. |
| 잡아서 드래그 | 포인터가 목덜미에 붙고, 얼굴은 살짝 왼쪽을 본 채 몸과 발이 오른쪽 아래로 늘어집니다. 놓은 위치를 기억했다가 잠시 뒤 다시 움직입니다. |
| 우클릭 → **공 던져주기** | 공이 튀면 고양이가 쫓아가 공 옆에 멈춥니다. **혼자 돌아다니기**를 꺼 둔 상태에서도 놀 수 있습니다. |
| 우클릭 메뉴 | 수집 창을 열거나 **혼자 돌아다니기**, 크기, 저전력 모드를 설정합니다. |

이름은 **홈 → 이름 옆 연필 버튼** 또는 **도감 상세**에서 바꿀 수 있습니다. 바탕화면에 다른 고양이를 띄워 두었다면 홈의 **바탕화면 고양이**에서도 그 이름을 편집할 수 있습니다. 한곳에 머물게 하려면 **혼자 돌아다니기**를 끄세요. macOS의 **동작 줄이기**를 켠 경우에도 고양이는 자동으로 이동하지 않습니다.

<img src="./docs/screenshots/desktop-cat.gif" width="576" alt="바탕화면 고양이가 걷고 그루밍하고 뒹군 뒤 나비를 따라가는 예시">

<p>
  <img src="./docs/screenshots/desktop-carried.png" width="200" alt="들어 올리면 왼쪽을 보고 몸과 발이 오른쪽 아래로 늘어지는 고양이">
  <img src="./docs/screenshots/desktop-petted.png" width="200" alt="쓰다듬으면 눈을 감고 하트가 뜨는 고양이">
</p>

바탕화면 고양이에게 외부 도구의 상태를 표시하려면 해당 도구에서 `harmon-usagebar://agent?state=working&label=Codex`와 같은 주소를 엽니다. 상태는 `working`, `waiting`, `done`, `idle`이며, `label`과 `message`는 URL 인코딩해 전달합니다.

수집 흐름과 로컬 사용량 파서 일부는 [PokeTokenBar](https://github.com/chattymin/PokeTokenBar)를 참고했습니다. 이식한 코드의 라이선스는 [외부 코드 고지](./THIRD_PARTY_NOTICES.md)에 있습니다.

## Claude Code 사용량 추가

Claude Code가 상태줄에 5시간·주간 한도를 전달하는 계정에서 사용할 수 있습니다. [Claude Code 상태줄 문서](https://code.claude.com/docs/en/statusline)

1. UsageBar 메뉴의 **도구 연결 안내**를 열고 **Claude 사용량 켜기**를 누릅니다.
2. **상태줄 설정 복사**를 누릅니다. 복사한 JSON에는 실행 중인 UsageBar의 실제 앱 경로가 들어 있습니다.
3. 실제로 쓰는 Claude Code 세션에서 `/status`를 열고 **Setting sources**를 확인하세요. 쓸 설정에서 `statusLine`을 추가합니다. 새 파일에는 전체 JSON을 붙여 넣고 나머지 설정이 있는 파일에는 바깥 중괄호 안에 `statusLine` 항목만 추가하세요. 이미 상태줄을 쓰면 아래 래퍼 방식을 사용합니다.
4. UsageBar에서 **연결 확인 시작**을 누른 뒤 Claude Code에서 응답을 한 번 받으세요. UsageBar에 **수신 확인됨**과 새 수신 시각이 표시되면 연결된 상태입니다. **지금 수신 확인**을 누르면 즉시 캐시를 읽고, 평소에는 15초마다 확인합니다.

사용자 설정은 기본적으로 `~/.claude/settings.json`입니다. Claude Code 실행 환경에 `CLAUDE_CONFIG_DIR`을 지정했다면 해당 폴더의 `settings.json`을 확인하세요. `/status`는 설정 출처를 보여줍니다. 같은 항목이 여러 곳에 있다면 관리 설정, `--settings`, 프로젝트 로컬 설정, 프로젝트 공유 설정, 사용자 설정 순으로 적용됩니다. 프로젝트 공유 상태줄을 개인 세션에서 유지하려면 기존 상태줄 설정을 프로젝트 로컬 설정에 복사한 뒤 래퍼를 지정하세요. 조직 정책이 상태줄을 지정하거나 차단하면 관리자에게 적용 가능 여부를 확인하세요. [Claude 설정 우선순위](https://code.claude.com/docs/en/settings#settings-precedence) · [환경 변수](https://code.claude.com/docs/en/env-vars)

Claude 토큰으로 고양이를 키우는 기능은 **설정 → 추적할 도구 → Claude Code**에서 설정합니다. 도구 연결 안내에서 사용량 표시를 켜면 이 추적도 함께 켜집니다.

### 기존 상태줄을 유지하는 방법

1. 지금 쓰는 `statusLine.command` 값을 따로 복사해 두세요. `python3`, `node`처럼 스크립트를 실행하는 명령과 뒤에 붙은 옵션까지 포함합니다.
2. 아래 래퍼를 Claude Code가 실행할 수 있는 곳에 저장하세요. 기본 사용자 설정을 쓴다면 `~/.claude/usagebar-statusline.sh`에 둘 수 있습니다. 첫 번째 파이프 뒤의 UsageBar 명령은 **상태줄 설정 복사**로 가져온 `command` 값으로 바꾸세요. `python3 …` 줄 전체는 1단계에서 복사한 기존 명령으로 바꾸세요. 래퍼가 같은 JSON을 두 명령에 전달하고 기존 상태줄의 출력을 표시합니다.
3. 적용할 설정의 `statusLine.command` 값에 `/bin/bash '/래퍼의/전체/경로/usagebar-statusline.sh'`를 지정하세요. `padding`, `refreshInterval` 같은 설정은 그대로 두세요. UsageBar에서 **연결 확인 시작**을 누른 뒤 Claude Code에서 응답을 받아 기존 상태줄과 UsageBar의 새 수신 시각을 확인하세요.

```bash
#!/bin/bash
usagebar_statusline_input=$(
  cat
  printf '.'
)
usagebar_statusline_input=${usagebar_statusline_input%.}
printf '%s' "$usagebar_statusline_input" | '/path/to/CodexUsageMenuBar.app/Contents/MacOS/CodexUsageMenuBar' --capture-claude-usage >/dev/null
printf '%s' "$usagebar_statusline_input" | (
  # 이 명령을 기존 statusLine.command 전체로 바꾸세요.
  python3 "$HOME/.claude/statusline.py" --compact
)
```

### 갱신과 연결 해제

Claude Code가 사용량을 보내면 UsageBar가 마지막 수신 시각을 갱신합니다. 리셋 시각을 지난 값은 숨기고 새 데이터를 기다립니다. 앱을 옮긴 뒤에는 적용 중인 상태줄이나 래퍼에서 UsageBar의 경로를 갱신하고 **연결 확인 시작**으로 새 데이터가 들어오는지 확인하세요.

메뉴바에서 숨기려면 **Claude 사용량 표시**를 끕니다. 상태줄 전송을 멈추려면 Claude Code 설정에서 UsageBar 명령을 빼거나 기존 상태줄 설정을 복원하세요. 로컬 토큰 추적은 **설정 → 추적할 도구 → Claude Code**에서 끕니다.

## Codex 사용 기록과 그래프

**사용량 → Codex 한도**에 있는 그래프에서 `1h`, `6h`, `1d`, `7d`, `30d` 기간을 선택합니다. 시간대별 일반 입력·캐시 입력·출력 토큰 그래프와 모델별 사용 기록, 입력·출력 및 추론 강도별 토큰 합계를 볼 수 있습니다.

**Codex 한도** 화면을 열면 이 Mac의 `~/.codex/sessions`와 `~/.codex/archived_sessions` JSONL 기록을 읽습니다. 원본 대화 내용은 보관하거나 전송하지 않습니다. 응답 ID가 있는 사용 기록은 중복을 제거하며, 이전 형식은 누적 카운터 차이로 복원합니다. 따라서 기록 수는 질문 수와 다릅니다. 캐시 입력은 입력에, 추론 출력은 출력에 포함되며 전체 합계에 다시 더하지 않습니다.

다른 기기·삭제된 기록·압축된 `.zst` 기록은 포함되지 않습니다. 읽지 못한 파일 수는 화면에 안내합니다. 기록이 없는 기간은 실제 사용량 0을 뜻하지 않으며, 토큰 합계는 구독 잔여율이나 실제 청구액과 별개입니다.

## 기술적 특징

| 영역 | 구현 |
| --- | --- |
| 데이터 연동 | Codex는 `codex app-server --stdio`의 `account/rateLimits/read` 응답을 읽고, Claude Code는 상태줄의 `rate_limits`를 받아 사용 |
| 상태 관리 | `@MainActor` 저장소와 Combine으로 메뉴바, popover, 캐시 상태를 일관되게 동기화 |
| 장애 대응 | Codex는 마지막 정상 값을 보존하고 실패 시 재시도. Claude Code의 캐시는 정상 수신 시 갱신하고 기간별로 만료 |
| macOS 통합 | AppKit `NSStatusItem`, SwiftUI popover, `SMAppService` 로그인 항목, wake/display 알림 처리 |
| 로컬 저장 | UI 설정과 Codex 한도는 `UserDefaults`에, Claude Code 요약과 고양이 SQLite는 Application Support에 저장 |
| 품질 관리 | SwiftPM, Swift Testing 회귀 테스트, `swift-format`, GitHub Actions 빌드 검증 |

외부 패키지 의존성 없이 Apple 프레임워크만 사용합니다.

## 아키텍처

```mermaid
flowchart LR
  Trigger[Timer / Menu Open / Wake] --> Store[UsageStore]
  Store --> Client[CodexRateLimitClient]
  Client --> Process[codex app-server]
  Process --> Protocol[account/rateLimits/read]
  Protocol --> Parser[RateLimitParser]
  Parser --> Store
  Store --> Cache[(UserDefaults)]
  Cache --> Store
  Store --> StatusItem[NSStatusItem Gauge]
  Store --> Popover[SwiftUI Popover]
  Claude[Claude Code statusLine] --> Capture[UsageBar capture command]
  Capture --> ClaudeCache[(Local JSON snapshot)]
  ClaudeCache --> ClaudeMenu[Claude menu item and popover]
  Logs[지원 도구의 로컬 로그] --> Scan[Codex 파서와 도구별 리더]
  Scan --> CatStore[CatCollectionStore]
  CatStore --> CatDB[(SQLite 수집 기록)]
  CatStore --> Popover
  CatStore --> Desktop[AppKit 바탕화면 고양이]
  Motion[CatDesktopMotion] --> Desktop
```

Codex의 사용량 조회 순서입니다.

1. 일반적인 설치 경로와 현재 `PATH`에서 실행 가능한 `codex`를 찾습니다.
2. `codex app-server --stdio`를 하위 프로세스로 실행합니다.
3. 초기화 요청과 `account/rateLimits/read` 요청을 JSONL로 전송합니다.
4. 응답 ID를 기준으로 필요한 JSON-RPC 결과만 선택하고 10,080분 주간 창을 우선합니다. 주간 창이 없으면 기간이 확인되는 가장 긴 창을 사용하며, 제목·리셋 시각·툴팁에 그 기간을 표시합니다.
5. `usedPercent`를 `100 - usedPercent`로 변환하고 0~100 범위로 제한해 잔여율을 계산합니다.
6. 선택된 기간과 정상 스냅샷을 로컬에 캐시하고 메뉴바와 상세 화면을 갱신합니다. 기간 정보가 없는 이전 버전의 캐시는 복원하지 않고 다시 조회합니다.

Codex app-server 계약은 [OpenAI Codex app-server 문서](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md)에 공개되어 있습니다. 이 프로토콜이 변경되면 UsageBar의 파서도 업데이트가 필요할 수 있습니다.

고양이 수집은 선택한 도구의 로컬 사용 기록을 읽고, 같은 기록이 겹치면 한 번만 성장과 코인에 적용합니다. 수집 결과는 SQLite에 저장되고, 바탕화면 고양이는 AppKit 패널에서 움직입니다.

## 기술 스택

- Swift 6.2, Swift Concurrency
- SwiftUI, AppKit, Combine
- Foundation `Process` 및 JSON decoding
- ServiceManagement `SMAppService`
- SQLite, Swift Package Manager, Swift Testing
- GitHub Actions, `swift-format`

## 빌드 및 실행

직접 빌드하려면 Swift 6.2 이상이 필요합니다. 터미널에서 `swift --version`을 확인하세요. 개발자 도구가 없다면 `xcode-select --install`을 실행하세요. [Apple 개발자 도구 설치 안내](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/)

```sh
git clone https://github.com/Harmon96/usagebar-for-codex.git &&
cd usagebar-for-codex &&
zsh ./scripts/build-app.sh &&
open ./dist/CodexUsageMenuBar.app
```

## 배포 방식

설치 이미지는 Apple Silicon과 Intel용 앱을 하나로 묶습니다. 로컬에서 설치 화면을 확인할 때는 아래 명령으로 `dist/UsageBar-local.dmg`를 만드세요.

```sh
zsh ./scripts/build-dmg.sh --local --arch universal
```

Apple 공증을 받는 정식 배포용 `dist/UsageBar.dmg`를 만들려면 키체인의 Developer ID Application 인증서와 `notarytool` 프로필을 지정하세요. 프로필은 `xcrun notarytool store-credentials`로 키체인에 만들 수 있습니다. 서명, 공증, 티켓 검증과 Gatekeeper 평가를 통과한 이미지가 생성됩니다. [Apple 앱 패키징과 공증 안내](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

```sh
zsh ./scripts/build-dmg.sh --release \
  --sign-identity "$USAGEBAR_SIGN_IDENTITY" \
  --notary-profile "$USAGEBAR_NOTARY_PROFILE" \
  --version 1.0.0
```

### GitHub 프리뷰 배포

프리뷰에는 `main`의 [CI](./.github/workflows/ci.yml)에서 생성한 Universal DMG를 사용합니다. Apple Silicon과 Intel 검증을 통과한 실행에서 `UsageBar-local.dmg`를 받아 `UsageBar.dmg`로 이름을 바꾸고, 해당 파일의 SHA-256을 `UsageBar.dmg.sha256`에 기록하세요. 두 파일을 같은 커밋의 프리뷰 태그에 첨부하고 GitHub의 **Pre-release**로 게시합니다. 릴리스 노트에는 Apple 미공증 여부와 해당 버전에서 확인한 연결 범위를 적으세요.

### GitHub 정식 배포

[macOS release 워크플로](./.github/workflows/release.yml)는 `main`에서 수동으로 실행합니다. 현재 `main` 커밋에 `vX.Y.Z` 태그를 푸시한 뒤 브랜치에서 `main`을 선택하세요. 서명과 공증을 마친 같은 DMG를 Apple Silicon(macOS 26)과 Intel(macOS 15)에서 검증합니다. 기본값은 DMG와 SHA-256을 워크플로 실행 결과에 저장합니다. `publish`를 켜면 그 파일을 릴리스 초안에 올리고, GitHub가 받은 두 파일의 SHA-256이 모두 일치할 때 [GitHub Releases](https://github.com/Harmon96/usagebar-for-codex/releases)에 게시합니다.

GitHub 저장소의 `macos-release` 환경에 서명용 비밀값 `DEVELOPER_ID_P12_BASE64`와 `DEVELOPER_ID_P12_PASSWORD`, 공증용 비밀값 `NOTARY_API_KEY_BASE64`를 등록하세요. 서명 키는 Developer ID Application 인증서와 개인 키를 담은 P12입니다. 공증 키는 App Store Connect 팀 API 키의 P8 파일입니다. 두 파일을 Base64로 등록하고, 같은 환경에 변수 `NOTARY_API_KEY_ID`와 `NOTARY_API_ISSUER_ID`를 설정합니다.

## 검증

macOS 15 이상에서 Swift 6.2 이상과 Python 3로 전체 테스트를 실행할 수 있습니다. 도구 연결은 모의 Codex·Claude 응답으로 확인하며, 설치 테스트에는 격리된 임시 사용자 프로필을 씁니다.

```sh
python3 scripts/test-all.py
```

터미널에 표시되는 `index.html`을 브라우저에서 여세요. 보고서에는 단계별 통과 여부와 실행 시간, 상세 로그, Swift 테스트별 결과, 앱이 그린 고양이 동작 이미지가 담깁니다. 실행할 때마다 `.build/test-results/` 아래에 새 결과가 생깁니다.

| 검사 | 확인하는 동작 |
| --- | --- |
| 보고서와 포맷 | 실패·건너뜀 표시, 기존 보고서 보존, Swift 코드 형식 |
| Swift 테스트 | 도구별 사용량과 한도 계산, 메뉴 설정, 수집·복구·중복 적립, 바탕화면 고양이 조작과 렌더링 |
| JSONL 5만 건 | 최초 집계, 그대로 다시 읽기, 한 건 추가 후 표본 수·성장·코인·일별 합계 및 소요 시간 |
| DMG와 릴리스 | Universal 앱 빌드, 설치 이미지 구성·서명·체크섬 검증, 모의 릴리스 게시와 실패 처리 |
| 첫 설치와 업데이트 | 첫 고양이 획득, 공개 preview.1에서 업데이트한 뒤 수집 기록·설정 유지, 백업 복구 |

첫 실행과 업데이트 검사는 GitHub에서 공식 `v1.0.0-preview.1` DMG를 내려받아 고정된 SHA-256과 대조합니다. 미리 받은 파일이 있다면 `python3 scripts/test-all.py --previous-dmg /파일/경로/UsageBar.dmg`로 실행하세요. 일부 검사가 실패해도 독립된 단계는 계속 실행하고, 마지막에 실패를 종료 코드로 알립니다.

GitHub에서는 **Actions → CI → 실행 기록**의 요약에서 **테스트 보고서 내려받기**를 누르세요. 압축을 풀고 `index.html`을 열면 됩니다. Apple Silicon에서 전체 검사가 통과하면 **Test the packaged app on Intel macOS 15** 작업이 같은 DMG의 SHA-256을 확인하고 네이티브 Intel에서 패키지 실행 파일을 구동합니다. [CI 실행 기록](https://github.com/Harmon96/usagebar-for-codex/actions/workflows/ci.yml)

Swift 테스트만 돌릴 때는 `swift test`를, 성능을 특정 커밋과 비교할 때는 `bash Tests/Performance/run-collection-benchmark.sh <기준-커밋>`을 사용하세요.

정식 DMG가 준비되면 UsageBar를 써 본 적 없는 macOS 계정에서 내려받아 설치하세요. 메뉴바에서 앱을 열어 Codex·Claude Code 연결 결과와 새 사용량이 첫 고양이 성장에 반영되는지 확인하세요. 이전 버전을 사용하던 계정에서는 앱을 교체한 뒤 설정과 수집 기록이 유지되는지 확인하세요. [Apple 배포 검증 안내](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

## 프로젝트 구조

```text
.
├── .github/workflows/                 # macOS CI와 정식 릴리스
├── Resources/                        # 앱 번들 메타데이터와 아이콘
├── Sources/CodexUsageMenuBar/
│   ├── CodexUsageMenuBarApp.swift     # 앱 진입점과 한도 표시
│   ├── UsageBarSetupView.swift       # 도구 연결 안내
│   ├── ClaudeUsageSnapshot.swift    # Claude 상태줄과 캐시
│   ├── CatCollectionStore.swift     # 수집·성장·상점 상태
│   ├── CatCatalog.swift             # 102종 도감
│   ├── CatArt.swift                 # 고양이 픽셀 아트
│   ├── CatDesktopController.swift   # 바탕화면 창과 조작
│   ├── CatDesktopMotion.swift       # 이동과 동작 순서
│   └── Providers/                   # 도구별 로컬 기록 파싱
├── Tests/CodexUsageMenuBarTests/      # 앱 동작·파싱·저장·렌더링 회귀 테스트
├── scripts/test-all.py               # 전체 테스트 실행과 HTML 결과
├── scripts/build-app.sh               # 앱 번들 생성·서명·검증
├── scripts/build-dmg.sh               # 설치 이미지 생성·공증·검증
├── docs/screenshots/                 # 예시 화면과 바탕화면 GIF
├── Package.swift
├── CONTRIBUTING.md
├── SECURITY.md
└── LICENSE
```

## 개인정보 및 로컬 데이터

- 앱 자체 telemetry, analytics, 광고 SDK 또는 원격 로그 전송은 없습니다.
- UsageBar 자체는 외부 API에 직접 요청하지 않습니다. Codex CLI는 기존 로그인 상태로 사용량을 조회하며, Claude Code는 상태줄 입력으로 사용량을 전달합니다.
- Claude 연동은 두 기간의 사용률·리셋 시각과 마지막 수신 시각만 로컬 Application Support에 저장합니다.
- Codex 인증 파일, 브라우저 쿠키, Keychain 항목 또는 API 키를 직접 조회하거나 자체 저장하지 않습니다.
- 원본 app-server 응답은 디스크에 기록하지 않습니다.
- Codex 하위 프로세스에는 현재 프로세스 환경이 전달되므로 공식 Codex CLI를 신뢰할 수 있는 경로에 설치해 사용해야 합니다.
- UI 설정과 마지막 정상 Codex 한도는 macOS `UserDefaults`에 저장합니다. 고양이 이름과 성장 상태, 코인과 가방, 로컬 사용량 집계는 별도 SQLite 파일에 저장합니다.
- `Usage 열기`를 누르면 해당 서비스의 사용량 페이지가 기본 브라우저에서 열립니다.

앱을 종료하고 로그인 시 자동 실행을 먼저 끈 뒤, UI 설정과 Codex 캐시를 초기화하려면 다음 명령을 사용하세요.

```sh
defaults delete app.usagebar.menubar
```

Claude 캐시만 비우려면 Claude Code 설정에서 UsageBar 명령을 먼저 뺀 뒤 `~/Library/Application Support/app.usagebar.menubar/claude-usage.json`을 지웁니다.

## 문제 해결

### 상자가 계속 보임

**설정 → 추적할 도구**에서 실제로 쓰는 도구가 켜져 있는지 확인하세요. 해당 도구에서 새 응답을 받은 뒤 팝오버 오른쪽 위 새로고침 버튼을 누릅니다. 홈에서 첫 고양이를 만나기까지의 진행 상황을 확인할 수 있습니다.

### Claude 사용량이 갱신되지 않음

- **연결 확인 시작**을 누르고 Claude Code에서 응답을 받은 뒤 마지막 수신 시각을 확인하세요. 5시간·주간 한도는 Claude Code가 제공하는 계정에서 표시됩니다.
- `/status`에서 현재 세션이 불러온 설정을 확인하세요. 적용 중인 `statusLine.command`에 현재 앱 경로가 들어 있는지, 기존 상태줄을 유지 중이라면 래퍼가 같은 입력을 UsageBar에도 전달하는지 확인하세요. [Claude Code 상태줄 문제 해결](https://code.claude.com/docs/en/statusline#troubleshooting)

### Codex CLI를 찾을 수 없음

터미널에서 `codex --version`으로 설치를 확인하세요. UsageBar는 일반 설치 경로와 앱의 `PATH`, nvm의 Node 설치 폴더를 확인합니다. 터미널에서만 `codex`가 동작하면 `command -v codex`로 나온 전체 경로를 복사한 뒤 **도구 연결 안내 → CLI 경로 직접 지정 → 경로 적용**으로 등록하세요. 설치 위치가 바뀌면 경로를 다시 적용하거나 **자동 찾기로 되돌리기**를 누르세요.

### 값이 STALE로 표시됨

Codex CLI 로그인 상태와 네트워크 연결을 확인한 뒤 `새로고침`을 누르세요. 앱은 마지막 정상 값을 유지하며 30초, 2분, 5분 간격으로 다시 시도합니다.

### SwiftPM manifest 또는 SDK 오류

`swift --version`, `xcode-select -p`로 활성 toolchain을 확인하세요. Swift 컴파일러와 macOS SDK가 서로 다른 Command Line Tools 설치에서 섞여 있으면 빌드가 실패할 수 있습니다.

## 제한 사항

- Codex CLI의 app-server 응답 형식이 변경되면 앱 업데이트가 필요할 수 있습니다.
- 메뉴바 최종 배치는 macOS 버전, 디스플레이 배율과 사용 중인 메뉴바 항목 수에 따라 달라질 수 있습니다.

## 기여

버그 제보와 개선 제안은 환영합니다. 인증 정보나 원본 사용량 응답을 이슈에 첨부하지 말고, 개발 및 검증 절차는 [CONTRIBUTING.md](./CONTRIBUTING.md)를 확인해 주세요. 보안 문제는 공개 이슈 대신 [SECURITY.md](./SECURITY.md)의 비공개 제보 절차를 이용해 주세요.

## 라이선스

이 프로젝트는 [MIT License](./LICENSE)로 배포됩니다.

Built by [Harmon96](https://github.com/Harmon96).

# 작업실 고양이

[![CI](https://github.com/Harmon96/usagebar-for-codex/actions/workflows/ci.yml/badge.svg)](https://github.com/Harmon96/usagebar-for-codex/actions/workflows/ci.yml)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white)
[![MIT License](https://img.shields.io/github/license/Harmon96/usagebar-for-codex)](./LICENSE)

코딩하는 동안 맥 바탕화면에서 고양이가 자랍니다. 메뉴바에서는 Codex와 Claude Code의 남은 사용량을 확인할 수 있고, 새 버전에서는 도감에 고양이 105종이 등장합니다.

**macOS 15 이상 · Apple Silicon과 Intel 지원**

[**Mac용 공개 프리뷰 다운로드**](https://github.com/Harmon96/usagebar-for-codex/releases/download/v1.0.0-preview.2/UsageBar.dmg) · [모든 릴리스](https://github.com/Harmon96/usagebar-for-codex/releases)

현재 공개된 `v1.0.0-preview.2`는 **UsageBar**라는 이름의 Apple 미공증 프리뷰입니다. 아래에서 소개하는 105종 도감과 밥·물 주기는 새 이름의 배포 후보에 들어 있습니다. 휴대폰으로 보고 있다면 설치할 Mac에서 다운로드 링크를 여세요.

<details>
<summary>새 설치 화면 미리보기</summary>

<img src="./docs/screenshots/installing.png" width="600" alt="작업실 고양이 앱을 응용 프로그램 폴더로 끌어다 놓아 설치하는 Finder 창">

</details>

## 처음 시작하기

1. 위 다운로드 링크에서 `UsageBar.dmg`를 받으세요.
2. DMG를 열고 앱 아이콘을 옆의 **Applications(응용 프로그램)** 폴더로 드래그하세요.
3. Finder의 **응용 프로그램**에서 앱을 열고, 화면 위 메뉴바의 앱 아이콘을 누르세요.
4. 홈의 **Codex·Claude Code 연결 안내**에서 평소 쓰는 도구를 연결하세요. [직접 연결하기](#ai-도구-연결) · [에이전트에 설치 맡기기](#에이전트에-설치-맡기기)

<details>
<summary>처음 열 때 macOS가 차단하면</summary>

이 저장소에서 받은 파일인지 확인하세요. 실행을 원하면 **시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기**를 선택하세요. [Apple의 앱 실행 안내](https://support.apple.com/ko-kr/102445)

</details>

<details>
<summary>받은 파일 확인하기</summary>

[프리뷰 릴리스](https://github.com/Harmon96/usagebar-for-codex/releases/tag/v1.0.0-preview.2)에서 `UsageBar.dmg.sha256`을 DMG와 같은 폴더에 받으세요. 터미널에서 그 폴더로 이동한 뒤 아래 명령을 실행하면 일치할 때 `UsageBar.dmg: OK`가 표시됩니다.

```sh
shasum -a 256 -c UsageBar.dmg.sha256
```

</details>

### 기존 앱에서 업데이트

아래 순서는 새 이름의 설치본을 받았을 때 적용합니다. 수집 기록을 따로 보관하려면 기존 앱의 **설정 → 수집 저장 → 내보내기**에서 백업하세요.

1. 기존 앱에서 **로그인 시 자동 실행**을 사용했다면 먼저 끄고 앱을 종료하세요.
2. **응용 프로그램**에 있는 기존 `UsageBar.app`을 다른 폴더로 옮긴 뒤, 새 `작업실 고양이.app`을 **응용 프로그램**에 복사해 여세요. 새 앱을 처음 열면 기존 고양이와 성장 기록을 새 저장 위치로 가져옵니다. 메뉴바 설정도 이어서 사용할 수 있습니다.
3. Claude Code를 연결해 뒀다면 새 앱의 **도구 연결 안내 → 상태줄 설정 복사**에서 명령을 받아 적용하세요. 별도 래퍼를 쓴다면 래퍼 안의 앱 경로를 갱신하세요. Claude Code에서 응답을 받아 **수신 확인됨**이 나타나는지 확인하세요. [Claude Code 연결 순서](#claude-code-사용량-추가)
4. 로그인 시 자동 실행을 사용하던 경우 새 앱에서 다시 켜고, macOS **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램**에서 등록 상태를 확인하세요.

<p>
  <img src="./docs/screenshots/collection-home.png" width="250" alt="매일 쌓인 토큰으로 고등어 고양이를 키우는 작업실 고양이 홈 화면">
  <img src="./docs/screenshots/collection-catalog.png" width="250" alt="고양이 종류별 수집 현황과 고양이 카드가 있는 도감">
</p>

샘플 기록으로 본 홈과 도감입니다. [바탕화면에서 움직이는 고양이 보기](#바탕화면-고양이)

### 에이전트에 설치 맡기기

앱을 사용할 Mac에서 Codex나 Claude Code를 열고 아래 요청을 그대로 붙여넣으세요.

```text
이 Mac에 작업실 고양이를 설치하고 제가 쓰는 도구를 연결해 주세요.
공식 저장소는 https://github.com/Harmon96/usagebar-for-codex 입니다.

1. macOS 15 이상인지 확인해 주세요. Releases에서 설치할 버전의 DMG와 같은 이름의 .sha256 파일을 받아 주세요.
   새 이름의 공개판이 준비되기 전에는 v1.0.0-preview.2의 UsageBar.dmg와 UsageBar.dmg.sha256을 써 주세요.
   받은 두 파일이 있는 폴더에서 shasum -a 256 -c <체크섬 파일명>으로 일치 여부를 확인해 주세요.
2. 기존 앱을 새 이름의 앱으로 업데이트한다면 README의 '기존 앱에서 업데이트' 순서를 따라 주세요.
   새로 설치한다면 DMG 안의 앱을 응용 프로그램에 복사해 열어 주세요.
   미공증 앱이라 macOS가 차단하면 제가 직접 확인하겠습니다.
3. 제가 쓸 도구를 확인해 주세요. Codex는 codex login status로 ChatGPT 계정 로그인 여부를 확인하고,
   앱의 ‘도구 연결 안내’에서 ‘새로고침’을 누른 뒤 잔여율이 보이는지 확인해 주세요.
   앱이 CLI를 찾지 못하면 command -v codex로 확인한 경로를 ‘CLI 경로 직접 지정’에서 적용해 주세요.
4. Claude Code를 쓴다면 ‘Claude 사용량 켜기’를 누르고, 실제 세션의 /status에서 설정 출처를 확인해 주세요.
   ‘상태줄 설정 복사’의 명령을 적용할 때 기존 상태줄과 옵션은 유지해 주세요. 조직 정책이 관리하는 설정이면 알려 주세요.
   ‘연결 확인 시작’을 누른 뒤 Claude Code에서 응답을 한 번 받고 ‘수신 확인됨’이 뜨는지 확인해 주세요.
5. 로그인과 인증 정보 입력은 제가 직접 하겠습니다. 마지막에 설치한 버전과 연결 결과를 알려 주세요.
```

### AI 도구 연결

연결 안내는 홈의 **Codex·Claude Code 연결 안내** 또는 수집 창 오른쪽 위의 **?** 버튼에서 열 수 있습니다. 첫 고양이를 만난 뒤에는 **?** 버튼을 사용하세요.

설치를 마친 뒤 연결만 맡기려면 앱의 **연결 요청 복사**를 누르고 같은 Mac에서 실행 중인 코딩 에이전트에 붙여넣으세요. 요청문에는 실행 중인 앱의 경로가 포함됩니다.

- **Codex**는 ChatGPT 계정으로 로그인한 뒤 **새로고침**을 눌러 잔여율을 확인하세요. API 키로 로그인한 상태라면 터미널에서 `codex login`으로 ChatGPT 계정을 연결하세요. 앱이 CLI를 찾지 못하면 연결 안내에서 실행 파일 경로를 지정하세요. [Codex 설치 안내](https://github.com/openai/codex#quickstart) · [경로 지정 방법](#codex-cli를-찾을-수-없음)
- **Claude Code**는 **Claude 사용량 켜기 → 상태줄 설정 복사**를 누르고 Claude Code 설정에 추가하세요. **연결 확인 시작**을 누른 뒤 Claude Code에서 응답을 한 번 받으세요. [Claude Code 연결 순서](#claude-code-사용량-추가)
- **다른 도구**를 쓴다면 **설정 → 추적할 도구**에서 고르세요. 도구를 켠 뒤 새로 쌓인 로컬 토큰부터 고양이 성장에 반영됩니다.

<img src="./docs/screenshots/getting-started.png" width="400" alt="연결 요청을 복사하고 Codex와 Claude Code의 상태를 확인하는 도구 연결 안내 창">

배포 후보에 테스트용 사용량을 연결한 화면입니다.

첫 고양이는 **보통** 속도에서 새로 기록된 토큰이 50만 개에 도달하면 만날 수 있습니다. 평소처럼 사용하다가 **홈**에서 상자 아래 진행률을 확인하세요. [고양이 수집](#고양이-수집)

진행률이 그대로이거나 사용량이 비어 있으면 사용 중인 도구의 확인 순서를 따라가세요. [문제 해결](#문제-해결)

Mac을 켤 때 작업실 고양이를 함께 열려면 **사용량 → Codex 한도 → 로그인 시 자동 실행**을 켭니다. macOS가 승인을 요청하면 **시스템 설정 → 일반 → 로그인 항목 및 확장 프로그램**에서 확인합니다. [Apple 로그인 항목 안내](https://support.apple.com/ko-kr/guide/mac-help/-mtusr003/mac)

> 작업실 고양이는 독립적으로 개발한 앱입니다. OpenAI, Codex, Anthropic, Claude는 각 권리자의 상표입니다.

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

새 버전 도감에는 생활 고양이 12종, 실제 품종 82종, 판타지 고양이 11종이 있습니다. 상자에서 태엽 고양이, 심해 초롱 고양이, 종이접기 고양이 중 한 마리가 나올 확률은 0.1%입니다. 도감 상세에서 고른 대표 고양이는 메뉴바와 바탕화면에 표시됩니다. [TICA 2026년 6월 Championship 품종 목록](https://tica.org/wp-content/uploads/2026/06/Standing-Rules-Version-C-3-June-2026.pdf)

- **사용량**에서 Codex 한도와 추적 도구별 합계, 활동 달력, 회고를 볼 수 있습니다.
- **설정**에서 성장 속도, 메뉴바 표시, 추적할 도구와 추가 폴더를 고릅니다. 수집을 쉬려면 **수집 끄기**를 누르세요. 다시 실행해도 꺼진 상태를 기억합니다.
- **설정 → 수집 저장**에서 백업, 내보내기, 복원을 할 수 있습니다. 수집 기록은 `~/Library/Application Support/app.usagebar.menubar/cats/v2/`에 저장합니다. 백업에는 고양이와 성장 진행률, 도감, 사용량 중복 집계를 방지하는 기록이 함께 들어갑니다.

추적 도구는 Codex, Claude Code, Gemini CLI, Antigravity, OpenCode, Hermes Agent, Cursor, Grok Build CLI, Copilot CLI, Kiro CLI, Pi Agent, omp, omo, Aside, Kimi Code, Devin CLI입니다. Cursor는 로컬에 남은 토큰만 집계하며 Kiro는 로컬 기록의 바이트 길이로 추정합니다. 고양이 카탈로그와 픽셀 그림은 앱에 포함되며 도감은 오프라인에서도 열립니다.

Hermes Agent는 세션별 누적 사용량을 저장합니다. 추적을 켜기 전에 열었던 세션은 첫 조회 때의 누적 토큰을 기준으로 이후 늘어난 양을 성장에 반영합니다. 비용은 추적을 켠 뒤 새로 열린 세션부터 집계합니다. [Hermes 세션 저장 방식](https://hermes-agent.nousresearch.com/docs/developer-guide/session-storage)

### 바탕화면 고양이

공개 프리뷰에서는 **설정 → 바탕화면 고양이 표시**로 시작하세요. 첫 고양이를 만나기 전에는 상자가 보입니다. 새 버전에서는 메뉴바 아이콘을 우클릭하면 현재 상태에 따라 **바탕화면 고양이 켜기** 또는 **바탕화면 고양이 끄기**가 표시됩니다.

새 버전의 고양이는 가만히 있을 때 귀를 쫑긋거리거나 기지개를 켜고, 몸을 말고 졸기도 합니다.

| 조작 | 고양이 반응 |
| --- | --- |
| 포인터 올리기 | 고양이 이름이 보입니다. |
| 연달아 쓰다듬기 | 한 번 클릭하면 하트가 뜨고, 두 번째에는 그르릉거립니다. 세 번째에는 누워서 배를 보여줍니다. |
| 잡아서 드래그 | 잡기 시작한 쪽을 바라보며 매달립니다. 놓은 자리에 잠시 머뭅니다. |
| 우클릭 → **밥 주기** 또는 **물 주기** | 고양이가 그릇에 고개를 숙여 밥을 먹거나 물을 핥아 마십니다. |
| 우클릭 → **공 던져주기** | 공이 왼쪽이나 오른쪽으로 튀면 고양이가 쫓아갑니다. |
| 우클릭 → 크기 선택 | **매우 작게**, **작게**, **중간**, **크게** 중에서 고릅니다. 현재 크기에는 체크 표시가 붙습니다. |

이름은 **홈 → 이름 옆 연필 버튼** 또는 **도감 상세**에서 바꿀 수 있습니다. 바탕화면에 다른 고양이를 띄워 두었다면 홈의 **바탕화면 고양이**에서도 그 이름을 편집할 수 있습니다. 한곳에 머물게 하려면 **혼자 돌아다니기**를 끄세요. macOS의 **동작 줄이기**를 켜면 자동 이동과 공 던지기가 꺼지고, 밥·물 주기와 쓰다듬기는 정지 자세로 표시됩니다.

<img src="./docs/screenshots/desktop-cat.gif" width="576" alt="바탕화면 고양이가 걷고 그루밍하고 뒹군 뒤 나비를 따라가는 예시">

<p>
  <img src="./docs/screenshots/desktop-carried.png" width="200" alt="왼쪽을 잡아 들어 올린 고양이가 목덜미 아래로 몸과 발을 늘어뜨린 모습">
  <img src="./docs/screenshots/desktop-petted.png" width="200" alt="쓰다듬으면 눈을 감고 하트가 뜨는 고양이">
</p>

바탕화면 고양이에게 외부 도구의 상태를 표시하려면 해당 도구에서 `harmon-usagebar://agent?state=working&label=Codex`와 같은 주소를 엽니다. 상태는 `working`, `waiting`, `done`, `idle`이며, `label`과 `message`는 URL 인코딩해 전달합니다.

수집 흐름과 로컬 사용량 파서 일부는 [PokeTokenBar](https://github.com/chattymin/PokeTokenBar)를 참고했습니다. 이식한 코드의 라이선스는 [외부 코드 고지](./THIRD_PARTY_NOTICES.md)에 있습니다.

## Claude Code 사용량 추가

Claude Code에 로그인되어 있으면 앱이 5시간·주간 한도를 자동으로 조회합니다. Claude Code 상태줄로 값을 받는 방법도 대안으로 남아 있습니다. [Claude Code 상태줄 문서](https://code.claude.com/docs/en/statusline)

1. 작업실 고양이에서 **도구 연결 안내**를 열고 **Claude 사용량 켜기**를 누릅니다.
2. **상태줄 설정 복사**를 누릅니다. 복사한 JSON에는 실행 중인 앱의 실제 경로가 들어 있습니다.
3. 실제로 쓰는 Claude Code 세션에서 `/status`를 열고 **Setting sources**를 확인하세요. 쓸 설정에서 `statusLine`을 추가합니다. 새 파일에는 전체 JSON을 붙여 넣고 나머지 설정이 있는 파일에는 바깥 중괄호 안에 `statusLine` 항목만 추가하세요. 이미 상태줄을 쓰면 아래 래퍼 방식을 사용합니다.
4. **연결 확인 시작**을 누른 뒤 Claude Code에서 응답을 한 번 받으세요. 작업실 고양이에 **수신 확인됨**과 새 수신 시각이 표시되면 연결된 상태입니다. **지금 수신 확인**을 누르면 즉시 캐시를 읽고, 평소에는 15초마다 확인합니다.

사용자 설정은 기본적으로 `~/.claude/settings.json`입니다. Claude Code 실행 환경에 `CLAUDE_CONFIG_DIR`을 지정했다면 해당 폴더의 `settings.json`을 확인하세요. `/status`는 설정 출처를 보여줍니다. 같은 항목이 여러 곳에 있다면 관리 설정, `--settings`, 프로젝트 로컬 설정, 프로젝트 공유 설정, 사용자 설정 순으로 적용됩니다. 프로젝트 공유 상태줄을 개인 세션에서 유지하려면 기존 상태줄 설정을 프로젝트 로컬 설정에 복사한 뒤 래퍼를 지정하세요. 조직 정책이 상태줄을 지정하거나 차단하면 관리자에게 적용 가능 여부를 확인하세요. [Claude 설정 우선순위](https://code.claude.com/docs/en/settings#settings-precedence) · [환경 변수](https://code.claude.com/docs/en/env-vars)

Claude 토큰으로 고양이를 키우는 기능은 **설정 → 추적할 도구 → Claude Code**에서 설정합니다. 도구 연결 안내에서 사용량 표시를 켜면 이 추적도 함께 켜집니다.

### 기존 상태줄을 유지하는 방법

1. 지금 쓰는 `statusLine.command` 값을 따로 복사해 두세요. `python3`, `node`처럼 스크립트를 실행하는 명령과 뒤에 붙은 옵션까지 포함합니다.
2. 아래 래퍼를 Claude Code가 실행할 수 있는 곳에 저장하세요. 기본 사용자 설정을 쓴다면 `~/.claude/workshop-cat-statusline.sh`에 둘 수 있습니다. 첫 번째 파이프 뒤의 앱 명령은 **상태줄 설정 복사**로 가져온 `command` 값으로 바꾸세요. `python3 …` 줄 전체는 1단계에서 복사한 기존 명령으로 바꾸세요. 래퍼가 같은 JSON을 두 명령에 전달하고 기존 상태줄의 출력을 표시합니다.
3. 적용할 설정의 `statusLine.command` 값에 `/bin/bash '/래퍼의/전체/경로/workshop-cat-statusline.sh'`를 지정하세요. `padding`, `refreshInterval` 같은 설정은 그대로 두세요. **연결 확인 시작**을 누른 뒤 Claude Code에서 응답을 받아 기존 상태줄과 작업실 고양이의 새 수신 시각을 확인하세요.

```bash
#!/bin/bash
statusline_input=$(
  cat
  printf '.'
)
statusline_input=${statusline_input%.}
printf '%s' "$statusline_input" | '/Applications/작업실 고양이.app/Contents/MacOS/CodexUsageMenuBar' --capture-claude-usage >/dev/null
printf '%s' "$statusline_input" | (
  # 이 명령을 기존 statusLine.command 전체로 바꾸세요.
  python3 "$HOME/.claude/statusline.py" --compact
)
```

### 갱신과 연결 해제

Claude Code가 사용량을 보내면 앱에 마지막 수신 시각이 표시됩니다. 리셋 시각을 지난 값은 숨기고 새 데이터를 기다립니다. 앱을 옮긴 뒤에는 적용 중인 상태줄이나 래퍼에서 앱 경로를 갱신하고 **연결 확인 시작**으로 새 데이터가 들어오는지 확인하세요.

메뉴바에서 숨기려면 **Claude 사용량 표시**를 끕니다. 상태줄 전송을 멈추려면 Claude Code 설정에서 앱 명령을 빼거나 기존 상태줄 설정을 복원하세요. 로컬 토큰 추적은 **설정 → 추적할 도구 → Claude Code**에서 끕니다.

## Codex 사용 기록과 그래프

**사용량 → Codex 한도**에 있는 그래프에서 `1h`, `6h`, `1d`, `7d`, `30d` 기간을 선택합니다. 시간대별 일반 입력·캐시 입력·출력 토큰 그래프와 모델별 사용 기록, 입력·출력 및 추론 강도별 토큰 합계를 볼 수 있습니다.

**Codex 한도** 화면은 이 Mac의 Codex 데이터 폴더에서 `sessions`와 `archived_sessions` 기록을 읽습니다. 기본 폴더는 `~/.codex`입니다. 별도 `CODEX_HOME`을 쓰는 경우 앱을 종료한 뒤 해당 변수가 설정된 터미널에서 `open -a "/Applications/작업실 고양이.app" --env "CODEX_HOME=$CODEX_HOME"`으로 여세요. 원본 대화 내용은 보관하거나 전송하지 않습니다. 응답 ID가 있는 사용 기록은 중복을 제거하며, 이전 형식은 누적 카운터 차이로 복원합니다. 따라서 기록 수는 질문 수와 다릅니다. 캐시 입력은 입력에, 추론 출력은 출력에 포함되며 전체 합계에 다시 더하지 않습니다.

다른 기기·삭제된 기록·압축된 `.zst` 기록은 포함되지 않습니다. 읽지 못한 파일 수는 화면에 안내합니다. 기록이 없는 기간은 실제 사용량 0을 뜻하지 않으며, 토큰 합계는 구독 잔여율이나 실제 청구액과 별개입니다.

## 개인정보 및 로컬 데이터

- 앱 자체 telemetry, analytics, 광고 SDK 또는 원격 로그 전송은 없습니다.
- Codex CLI는 기존 로그인 상태로 사용량을 조회합니다. Claude 사용량은 두 방법 중 최신 값을 씁니다. Claude Code 상태줄 입력을 받거나, Claude Code 로그인 토큰으로 `api.anthropic.com`의 사용량 엔드포인트를 5분마다 직접 조회합니다. 이 엔드포인트는 공식 문서가 없어 변경되면 조회가 실패하며, 그때는 마지막 값을 유지하고 사유를 표시합니다.
- Claude 연동은 두 기간의 사용률·리셋 시각과 마지막 수신 시각만 로컬 Application Support에 저장합니다.
- Claude 사용량 조회를 위해 Keychain의 `Claude Code-credentials` 항목에서 Claude Code 로그인 토큰을 읽습니다. 토큰은 요청 중 메모리에서만 쓰고 파일이나 로그에 저장하지 않습니다. macOS가 접근을 허용해 달라고 물을 수 있습니다.
- Codex 인증 파일, 브라우저 쿠키 또는 API 키를 직접 조회하거나 자체 저장하지 않습니다.
- 원본 app-server 응답은 디스크에 기록하지 않습니다.
- Codex 하위 프로세스에는 현재 프로세스 환경이 전달되므로 공식 Codex CLI를 신뢰할 수 있는 경로에 설치해 사용해야 합니다.
- UI 설정과 마지막 정상 Codex 한도는 macOS `UserDefaults`에 저장합니다. 고양이 이름과 성장 상태, 로컬 사용량 집계는 별도 SQLite 파일에 저장합니다.
- `Usage 열기`를 누르면 해당 서비스의 사용량 페이지가 기본 브라우저에서 열립니다.

앱을 종료하고 로그인 시 자동 실행을 먼저 끈 뒤, UI 설정과 Codex 캐시를 초기화하려면 다음 명령을 사용하세요.

```sh
defaults delete app.usagebar.menubar
```

Claude 캐시만 비우려면 Claude Code 설정에서 앱 명령을 먼저 뺀 뒤 `~/Library/Application Support/app.usagebar.menubar/claude-usage.json`을 지웁니다.

## 문제 해결

### 상자가 계속 보임

**설정 → 추적할 도구**에서 실제로 쓰는 도구가 켜져 있는지 확인하세요. 해당 도구에서 새 응답을 받은 뒤 팝오버 오른쪽 위 새로고침 버튼을 누릅니다. 홈에서 첫 고양이를 만나기까지의 진행 상황을 확인할 수 있습니다.

### Claude 사용량이 갱신되지 않음

- **연결 확인 시작**을 누르고 Claude Code에서 응답을 받은 뒤 마지막 수신 시각을 확인하세요. 5시간·주간 한도는 Claude Code가 제공하는 계정에서 표시됩니다.
- `/status`에서 현재 세션이 불러온 설정을 확인하세요. 적용 중인 `statusLine.command`에 현재 앱 경로가 들어 있는지, 기존 상태줄을 유지 중이라면 래퍼가 같은 입력을 앱에도 전달하는지 확인하세요. [Claude Code 상태줄 문제 해결](https://code.claude.com/docs/en/statusline#troubleshooting)

### Codex CLI를 찾을 수 없음

터미널에서 `codex --version`으로 설치를 확인하세요. 앱은 일반 설치 경로와 `PATH`, nvm의 Node 설치 폴더를 확인합니다. 터미널에서만 `codex`가 동작하면 `command -v codex`로 나온 전체 경로를 복사한 뒤 **도구 연결 안내 → CLI 경로 직접 지정 → 경로 적용**으로 등록하세요. 설치 위치가 바뀌면 경로를 다시 적용하거나 **자동 찾기로 되돌리기**를 누르세요.

### 값이 STALE로 표시됨

Codex CLI 로그인 상태와 네트워크 연결을 확인한 뒤 `새로고침`을 누르세요. 앱은 마지막 정상 값을 유지하며 30초, 2분, 5분 간격으로 다시 시도합니다.

### SwiftPM manifest 또는 SDK 오류

`swift --version`, `xcode-select -p`로 활성 toolchain을 확인하세요. Swift 컴파일러와 macOS SDK가 서로 다른 Command Line Tools 설치에서 섞여 있으면 빌드가 실패할 수 있습니다.

## 제한 사항

- Codex CLI의 app-server 응답 형식이 변경되면 앱 업데이트가 필요할 수 있습니다.
- 메뉴바 최종 배치는 macOS 버전, 디스플레이 배율과 사용 중인 메뉴바 항목 수에 따라 달라질 수 있습니다.

## 문의와 기여

아래 메일로 의견을 보내 주세요. 새 버전에서는 메뉴바 아이콘을 우클릭하고 **개발자에게 피드백**을 눌러도 메일 작성 창이 열립니다. 앱 버전과 macOS 버전을 적어 주시면 문제를 확인하는 데 도움이 됩니다. [피드백 메일](mailto:jaehyeok1584@gmail.com) · [GitHub Issues](https://github.com/Harmon96/usagebar-for-codex/issues)

[빌드와 배포](./docs/development.md) · [기여 방법](./CONTRIBUTING.md) · [보안 문제 비공개 제보](./SECURITY.md)

## 라이선스

이 프로젝트는 [MIT License](./LICENSE)로 배포됩니다.

Built by [Harmon96](https://github.com/Harmon96).

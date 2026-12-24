# 작업실 고양이 개발 및 배포

[사용자 설치 안내](../README.md) · [기여 안내](../CONTRIBUTING.md)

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
  Claude[Claude Code statusLine] --> Capture[작업실 고양이 수집 명령]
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

Codex app-server 계약은 [OpenAI Codex app-server 문서](https://github.com/openai/codex/blob/main/codex-rs/app-server/README.md)에 공개되어 있습니다. 프로토콜이 바뀌면 앱의 파서도 업데이트가 필요할 수 있습니다.

고양이 수집은 선택한 도구의 로컬 사용 기록을 읽고, 같은 기록이 겹치면 한 번만 성장에 반영합니다. 수집 결과는 SQLite에 저장되고, 바탕화면 고양이는 AppKit 패널에서 움직입니다.

## 기술 스택

- Swift 6.2, Swift Concurrency
- SwiftUI, AppKit, Combine
- Foundation `Process` 및 JSON decoding
- ServiceManagement `SMAppService`
- SQLite, Swift Package Manager, Swift Testing
- GitHub Actions, `swift-format`

## 빌드 및 실행

빌드할 소스의 저장소 루트에서 실행하세요. Swift 6.2 이상이 필요합니다. 터미널에서 `swift --version`을 확인하세요. 개발자 도구가 없다면 `xcode-select --install`을 실행하세요. [Apple 개발자 도구 설치 안내](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools/)

```sh
zsh ./scripts/build-app.sh &&
open './dist/작업실 고양이.app'
```

## 배포 방식

설치 이미지는 Apple Silicon과 Intel용 앱을 하나로 묶습니다. 배경은 `Resources/Installer/installer.tiff`에서, 창과 아이콘 위치는 `scripts/finder-layout.py`에서 관리합니다. 아래 명령으로 `dist/WorkshopCat-local.dmg`와 같은 이름의 `.sha256` 파일을 만듭니다. 체크섬을 확인한 뒤 DMG를 Finder에서 열면 설치 배치를 볼 수 있습니다.

```sh
zsh ./scripts/build-dmg.sh --local --arch universal
(cd dist && shasum -a 256 -c WorkshopCat-local.dmg.sha256)
```

Apple 공증을 받는 정식 배포용 `dist/WorkshopCat.dmg`를 만들려면 키체인의 Developer ID Application 인증서와 `notarytool` 프로필을 지정하세요. 프로필은 `xcrun notarytool store-credentials`로 키체인에 만들 수 있습니다. 서명, 공증, 티켓 검증과 Gatekeeper 평가를 통과한 이미지가 생성됩니다. [Apple 앱 패키징과 공증 안내](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

```sh
zsh ./scripts/build-dmg.sh --release \
  --sign-identity "$WORKSHOP_CAT_SIGN_IDENTITY" \
  --notary-profile "$WORKSHOP_CAT_NOTARY_PROFILE" \
  --version 1.0.0
```

### GitHub 프리뷰 배포

프리뷰에는 `main`의 [CI](../.github/workflows/ci.yml)에서 생성한 Universal DMG를 사용합니다. Apple Silicon과 Intel 검증을 통과한 실행에서 `WorkshopCat-local.dmg`를 받아 `WorkshopCat.dmg`로 이름을 바꾸고, 해당 파일의 SHA-256을 `WorkshopCat.dmg.sha256`에 기록하세요. 두 파일을 같은 커밋의 프리뷰 태그에 첨부하고 GitHub의 **Pre-release**로 게시합니다. 릴리스 노트에는 Apple 미공증 여부와 해당 버전에서 확인한 연결 범위를 적으세요.

새 설치본을 게시하면 README의 다운로드 링크와 체크섬 명령을 같은 릴리스의 `WorkshopCat.dmg`와 `WorkshopCat.dmg.sha256`으로 바꾸세요. 로그인하지 않은 브라우저에서 두 파일을 받아 체크섬을 확인하고, 설치·업데이트 안내와 공증 상태를 게시한 파일에 맞추세요.

### GitHub 정식 배포

[macOS release 워크플로](../.github/workflows/release.yml)는 `main`에서 수동으로 실행합니다. 검증한 변경이 반영된 `main` 커밋에 `vX.Y.Z` 태그를 푸시한 뒤 브랜치에서 `main`을 선택하세요. 서명과 공증을 마친 같은 DMG를 Apple Silicon(macOS 26)과 Intel(macOS 15)에서 검증합니다. 기본값은 DMG와 SHA-256을 워크플로 실행 결과에 저장합니다. `publish`를 켜면 그 파일을 릴리스 초안에 올리고, GitHub가 받은 두 파일의 SHA-256이 모두 일치할 때 [GitHub Releases](https://github.com/Harmon96/usagebar-for-codex/releases)에 게시합니다. 릴리스 노트는 `docs/releases/vX.Y.Z.md`가 있으면 그 내용을 쓰고, 없으면 GitHub가 자동으로 만듭니다.

GitHub 저장소의 `macos-release` 환경에 서명용 비밀값 `DEVELOPER_ID_P12_BASE64`와 `DEVELOPER_ID_P12_PASSWORD`, 공증용 비밀값 `NOTARY_API_KEY_BASE64`를 등록하세요. 서명 키는 Developer ID Application 인증서와 개인 키를 담은 P12입니다. 공증 키는 App Store Connect 팀 API 키의 P8 파일입니다. 두 파일을 Base64로 등록하고, 같은 환경에 변수 `NOTARY_API_KEY_ID`와 `NOTARY_API_ISSUER_ID`를 설정합니다.

## 검증

```sh
xcrun swift-format lint --configuration .swift-format --recursive Sources Tests Package.swift --strict
swift test
zsh ./scripts/build-app.sh
zsh ./scripts/build-dmg.sh --local --arch universal
zsh Tests/Distribution/verify-dmg.sh dist/WorkshopCat-local.dmg
bash Tests/Distribution/publish-release.sh
```

Command Line Tools의 Swift 6.2 환경에서 Swift Testing의 `Testing` 모듈을 찾지 못하면 테스트 프레임워크 경로를 지정하세요.

```sh
dev_frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
swift test -Xswiftc -F -Xswiftc "$dev_frameworks" \
  -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
  -Xlinker -rpath -Xlinker "$dev_frameworks"
```

GitHub Actions는 macOS에서 포맷 검사, 단위 테스트, 설치 이미지 검증을 실행합니다. 같은 이미지를 Apple Silicon(macOS 26)과 Intel(macOS 15)에서 읽기 전용으로 열어 번들 서명, macOS 최소 버전, 응용 프로그램 연결을 확인하고 각 실행 파일을 구동합니다. 배포 테스트는 한 아키텍처만 담은 이미지, 서명 요건을 충족하지 않는 이미지, 체크섬이 다른 이미지가 거부되는지도 확인합니다.

로컬에서 만든 새 DMG와 공개 프리뷰 DMG로 설치 및 업데이트 흐름을 재현할 수 있습니다. 이 테스트는 로그인한 Mac에서 임시 프로필을 만들고, 모의 Codex·Claude 데이터로 첫 고양이 획득, 업데이트 전후 수집 기록과 수집 설정 보존, 백업 복구를 확인합니다.

```sh
bash Tests/Distribution/smoke-installed-app.sh dist/WorkshopCat-local.dmg ~/Downloads/UsageBar.dmg
```

로컬 로그 성능은 JSONL 5만 건을 읽어 집계하는 첫 실행, 그대로 다시 읽는 경우, 한 건 추가한 경우로 측정합니다. 아래 명령은 현재 커밋과 작업트리의 실행을 비교하고, 각 단계에서 집계 시간과 메인 스레드의 최대 응답 간격을 별도로 출력합니다. 표본 수와 적립 토큰도 함께 검증합니다.

```sh
bash Tests/Performance/run-collection-benchmark.sh HEAD
```

정식 DMG가 준비되면 앱을 써 본 적 없는 macOS 계정에서 내려받아 설치하세요. 메뉴바에서 앱을 열어 Codex·Claude Code 연결 결과와 새 사용량이 첫 고양이 성장에 반영되는지 확인하세요. 이전 버전을 사용하던 계정에서는 앱을 교체한 뒤 설정과 수집 기록이 유지되는지 확인하세요. [Apple 배포 검증 안내](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

## 프로젝트 구조

```text
.
├── .github/workflows/                 # macOS CI와 정식 릴리스
├── Resources/                        # 앱 번들 메타데이터와 아이콘
├── Sources/CodexUsageMenuBar/
│   ├── CodexUsageMenuBarApp.swift     # 앱 진입점과 한도 표시
│   ├── UsageBarSetupView.swift       # 도구 연결 안내
│   ├── ClaudeUsageSnapshot.swift    # Claude 상태줄과 캐시
│   ├── ClaudeStatusLineConnection.swift # Claude Code 설정 연결과 해제
│   ├── CatCollectionStore.swift     # 고양이 수집과 성장 상태
│   ├── CatCatalog.swift             # 105종 도감
│   ├── CatArt.swift                 # 고양이 픽셀 아트
│   ├── CatDesktopController.swift   # 바탕화면 창과 조작
│   ├── CatDesktopMotion.swift       # 이동과 동작 순서
│   └── Providers/                   # 도구별 로컬 기록 파싱
├── Tests/CodexUsageMenuBarTests/      # 파싱·계산 회귀 테스트
├── scripts/build-app.sh               # 앱 번들 생성·서명·검증
├── scripts/build-dmg.sh               # 설치 이미지 생성·공증·검증
├── docs/screenshots/                 # 예시 화면과 바탕화면 GIF
├── Package.swift
├── CONTRIBUTING.md
├── SECURITY.md
└── LICENSE
```

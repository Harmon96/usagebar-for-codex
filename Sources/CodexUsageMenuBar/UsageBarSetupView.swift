import SwiftUI

@MainActor
struct UsageBarSetupView: View {
  let codexStatus: String
  let codexExecutablePath: String
  let isCodexRefreshing: Bool
  let isCodexConnected: Bool
  let claudeStatus: String
  let claudeEnabled: Bool
  let claudeCheck: ClaudeUsageConnectionCheck
  let claudeLastReceivedAt: Date?
  let onSetCodexExecutablePath: (String?) -> Bool
  let onRefreshCodex: () -> Void
  let claudeConnection: ClaudeStatusLineConnection.State
  let claudeConnectionError: String?
  let onConnectClaude: () -> Void
  let onDisconnectClaude: () -> Void
  let onCheckClaude: () -> Void
  let onEnableClaude: () -> Void
  let onCopyClaudeCommand: () -> Bool
  let onCopySetupRequest: () -> Bool
  let onClose: () -> Void

  @State private var setupRequestCopied: Bool?
  @State private var claudeSettingsCopied: Bool?
  @State private var codexPathInput = ""
  @State private var showCodexPathError = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      setupHeader
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          codexSetup
          claudeSetup
          Text("다른 도구는 설정 → 추적할 도구에서 켤 수 있습니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
      }
      Divider()
      HStack {
        Spacer()
        Button("닫기", action: onClose)
          .keyboardShortcut(.cancelAction)
      }
      .padding(12)
    }
    .frame(
      minWidth: 360, idealWidth: 410, maxWidth: .infinity,
      minHeight: 400, idealHeight: 610, maxHeight: .infinity,
      alignment: .topLeading
    )
  }

  private var setupHeader: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text("사용량 연결")
        .font(.title2.bold())
        .accessibilityAddTraits(.isHeader)
      Text("Codex와 Claude Code의 잔여 한도를 메뉴바에서 확인하세요.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)

      Button {
        setupRequestCopied = onCopySetupRequest()
        if setupRequestCopied == true { claudeSettingsCopied = nil }
      } label: {
        Label(setupRequestCopied == true ? "연결 요청 복사됨" : "연결 요청 복사", systemImage: "document.on.document")
      }
      .buttonStyle(.bordered)
      .controlSize(.large)
      .accessibilityIdentifier("usagebar.setup.copyRequest")
      if setupRequestCopied == false {
        Text("연결 요청을 복사하지 못했습니다.")
          .font(.caption)
          .foregroundStyle(.red)
      } else {
        Text("복사한 요청을 이 Mac의 코딩 에이전트에 붙여넣으세요. 직접 설정하려면 아래에서 쓰는 도구의 안내를 따라가세요.")
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(18)
  }

  private var codexSetup: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 9) {
        status(codexStatus)

        if !isCodexConnected {
          Text("Codex를 이미 쓰고 있다면 새로고침을 누르세요. 로그인이 필요하면 터미널에서 ChatGPT 계정으로 로그인하세요.")
            .fixedSize(horizontal: false, vertical: true)
          code("codex login")
        }

        HStack {
          Link("Codex CLI 설치 안내", destination: URL(string: "https://learn.chatgpt.com/docs/codex/cli")!)
          Spacer()
          Button("새로고침", action: onRefreshCodex)
            .disabled(isCodexRefreshing)
            .accessibilityIdentifier("usagebar.setup.refresh")
        }
        codexPathSettings
      }
      .font(.callout)
      .padding(.top, 4)
    } label: {
      Label("Codex", systemImage: "terminal")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
    }
  }

  private var codexPathSettings: some View {
    DisclosureGroup("CLI 경로 직접 지정") {
      VStack(alignment: .leading, spacing: 7) {
        Text("터미널에서는 Codex가 실행되는데 여기에서 찾을 수 없다면 `command -v codex`가 출력한 경로를 붙여넣으세요.")
          .foregroundStyle(.secondary)
        TextField("Codex 실행 파일 경로", text: $codexPathInput)
          .accessibilityIdentifier("usagebar.setup.codexPath")
          .onChange(of: codexPathInput) { _, _ in showCodexPathError = false }
        if showCodexPathError {
          Text("실행 가능한 파일의 전체 경로를 입력하세요.")
            .foregroundStyle(.red)
        }
        HStack {
          Button("경로 적용") { showCodexPathError = !onSetCodexExecutablePath(codexPathInput) }
            .disabled(isCodexRefreshing || codexPathInput.isEmpty)
          if !codexExecutablePath.isEmpty {
            Button("자동 찾기로 되돌리기") {
              if onSetCodexExecutablePath(nil) { codexPathInput = "" }
            }
            .disabled(isCodexRefreshing)
          }
        }
      }
      .padding(.vertical, 4)
      .onAppear { codexPathInput = codexExecutablePath }
    }
  }

  private var claudeSetup: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 9) {
        status(claudeStatus)

        if claudeEnabled, let claudeLastReceivedAt {
          Text("마지막 수신 \(claudeLastReceivedAt.formatted(date: .abbreviated, time: .shortened))")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        if !claudeConnection.isConnected {
          Text("Claude Code 설정에 사용량을 전달하는 명령을 추가합니다. 쓰던 상태줄과 다른 설정은 그대로 유지됩니다.")
            .fixedSize(horizontal: false, vertical: true)
          Button(claudeConnection.connectTitle, action: onConnectClaude)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("usagebar.setup.connectClaude")
        } else if !claudeEnabled {
          Button("Claude 사용량 켜기", action: onEnableClaude)
            .accessibilityIdentifier("usagebar.setup.enableClaude")
        } else {
          if claudeCheck == .awaitingCapture {
            Text("터미널에서 Claude Code에 메시지를 한 번 보내면 사용량이 표시됩니다.")
              .fixedSize(horizontal: false, vertical: true)
          }
          HStack {
            Button(claudeCheckButtonTitle, action: onCheckClaude)
              .accessibilityIdentifier("usagebar.setup.refreshClaude")
            if claudeConnection == .connected {
              Button("연결 해제", action: onDisconnectClaude)
                .accessibilityIdentifier("usagebar.setup.disconnectClaude")
            }
          }
        }
        if let claudeConnectionError {
          Text(claudeConnectionError)
            .font(.caption)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
        }
        if !claudeConnection.isConnected {
          Link("Claude Code 설치 안내", destination: URL(string: "https://code.claude.com/docs/en/quickstart")!)
        }
        claudeManualSettings
      }
      .font(.callout)
      .padding(.top, 4)
    } label: {
      Label("Claude Code", systemImage: "text.alignleft")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
    }
  }

  private var claudeCheckButtonTitle: String {
    switch claudeCheck {
    case .notStarted: "연결 확인 시작"
    case .awaitingCapture: "지금 수신 확인"
    case .verified: "다시 연결 확인"
    }
  }

  private var claudeManualSettings: some View {
    DisclosureGroup("상태줄 직접 설정") {
      VStack(alignment: .leading, spacing: 7) {
        Button(claudeSettingsCopied == true ? "상태줄 설정 복사됨" : "상태줄 설정 복사") {
          claudeSettingsCopied = onCopyClaudeCommand()
          if claudeSettingsCopied == true { setupRequestCopied = nil }
        }
        .accessibilityIdentifier("usagebar.setup.copyClaude")
        if claudeSettingsCopied == false {
          Text("상태줄 설정을 복사하지 못했습니다.")
            .font(.caption)
            .foregroundStyle(.red)
        }
        Text(
          "사용할 Claude Code 세션에서 `/status`를 실행해 불러온 설정을 확인하세요. 사용자 설정은 기본적으로 `~/.claude/settings.json`에 있고, `CLAUDE_CONFIG_DIR`을 쓰면 해당 폴더의 `settings.json`을 확인하세요."
        )
        .fixedSize(horizontal: false, vertical: true)
        Text("이미 상태줄을 쓰고 있다면 적용 중인 설정에서 기존 명령을 유지하세요. 조직 정책에서 상태줄을 지정하거나 제한하면 관리자에게 문의하세요.")
          .fixedSize(horizontal: false, vertical: true)
        Text("새 파일에는 복사한 JSON을 붙여넣고, 다른 설정이 있는 파일에는 `statusLine` 항목만 추가하세요.")
          .fixedSize(horizontal: false, vertical: true)
        Text("앱 이름이나 설치 위치가 바뀌었다면 현재 상태줄 명령이나 래퍼의 앱 경로를 복사한 경로로 갱신하세요.")
          .fixedSize(horizontal: false, vertical: true)
        Link(
          "기존 Claude 상태줄 유지 방법",
          destination: URL(
            string: "https://github.com/Harmon96/usagebar-for-codex#기존-상태줄을-유지하는-방법")!)
        Link(
          "Claude 설정 우선순위", destination: URL(string: "https://code.claude.com/docs/en/settings#settings-precedence")!)
      }
      .padding(.vertical, 4)
    }
  }

  private func status(_ description: String) -> some View {
    Label(description, systemImage: "info.circle")
      .font(.subheadline.weight(.medium))
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func code(_ snippet: String) -> some View {
    Text(verbatim: snippet)
      .font(.system(.caption, design: .monospaced))
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(8)
      .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
  }
}

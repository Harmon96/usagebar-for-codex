import SwiftUI

@MainActor
struct UsageBarSetupView: View {
  let codexStatus: String
  let codexExecutablePath: String
  let isCodexRefreshing: Bool
  let claudeStatus: String
  let claudeEnabled: Bool
  let onSetCodexExecutablePath: (String?) -> Bool
  let onRefreshCodex: () -> Void
  let onRefreshClaude: () -> Void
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
          Text("다른 도구의 로컬 토큰 기록은 고양이 수집의 설정에서 추적할 도구를 골라 연결할 수 있습니다.")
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

        Text("Codex CLI에 로그인한 다음 새로고침을 누르세요. 처음이라면 CLI 설치 후 터미널에서 로그인하세요.")
          .fixedSize(horizontal: false, vertical: true)
        code("codex login")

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

        if claudeEnabled {
          Text("상태줄을 설정한 뒤 Claude Code에서 응답을 한 번 받고 연결을 확인하세요.")
            .fixedSize(horizontal: false, vertical: true)
          HStack {
            Button(claudeSettingsCopied == true ? "상태줄 설정 복사됨" : "상태줄 설정 복사") {
              claudeSettingsCopied = onCopyClaudeCommand()
              if claudeSettingsCopied == true { setupRequestCopied = nil }
            }
            .accessibilityIdentifier("usagebar.setup.copyClaude")
            Button("연결 확인", action: onRefreshClaude)
              .accessibilityIdentifier("usagebar.setup.refreshClaude")
          }
          if claudeSettingsCopied == false {
            Text("상태줄 설정을 복사하지 못했습니다.")
              .font(.caption)
              .foregroundStyle(.red)
          }
          claudeManualSettings
        } else {
          Button("Claude 사용량 켜기", action: onEnableClaude)
            .accessibilityIdentifier("usagebar.setup.enableClaude")
          Text("메뉴바에 Claude 항목이 추가되고, 고양이 수집에서도 Claude Code의 로컬 사용량을 추적합니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .font(.callout)
      .padding(.top, 4)
    } label: {
      Label("Claude Code", systemImage: "text.alignleft")
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
    }
  }

  private var claudeManualSettings: some View {
    DisclosureGroup("상태줄 직접 설정") {
      VStack(alignment: .leading, spacing: 7) {
        Text("`~/.claude/settings.json`이 새 파일이거나 비어 있다면 복사한 JSON을 붙여넣으세요. 다른 설정만 있는 파일에는 `statusLine` 항목을 추가하세요.")
          .fixedSize(horizontal: false, vertical: true)
        Text("이미 상태줄을 쓰고 있다면 기존 `command` 값 전체를 보관하고 아래 안내를 따라 주세요.")
          .fixedSize(horizontal: false, vertical: true)
        Link(
          "기존 Claude 상태줄 유지 방법",
          destination: URL(
            string: "https://github.com/Harmon96/usagebar-for-codex#기존-상태줄을-유지하는-방법")!)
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

import Foundation
import Testing

@testable import CodexUsageMenuBar

@Suite("Codex app-server transport")
struct CodexAppServerTransportTests {
  @Test("Closes stdin after receiving the matching reply so the server can exit")
  func exchangesRequestsAndReplies() throws {
    let process = shell(
      """
      IFS= read -r request || exit 1
      [ "$request" = "request" ] || exit 2
      printf '%s\n' '{"id":1,"result":{}}' '{"method":"notification"}' '{"id":2,"result":{}}'
      if IFS= read -r extra; then exit 3; fi
      exit 0
      """)
    let output = try CodexAppServerTransport.exchange(Data("request\n".utf8), with: process, timeout: 5)
    #expect(String(decoding: output, as: UTF8.self).split(separator: "\n").last == #"{"id":2,"result":{}}"#)
    #expect(!process.isRunning)
  }

  @Test("A response split across pipe reads is assembled before ending the request")
  func acceptsFragmentedReply() throws {
    let process = shell(
      #"""
      IFS= read -r request || exit 1
      printf '%s' '{"id":'
      /bin/sleep 0.05
      printf '%s\n' '2,"result":{}}'
      if IFS= read -r extra; then exit 2; fi
      exit 0
      """#)
    let output = try CodexAppServerTransport.exchange(Data("request\n".utf8), with: process, timeout: 5)
    #expect(String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines) == #"{"id":2,"result":{}}"#)
  }

  @Test("Writes to a closed CLI pipe return a recoverable error")
  func closedPipeDoesNotTerminateApp() throws {
    let pipe = Pipe()
    try pipe.fileHandleForReading.close()
    #expect(throws: RateLimitFetchError.appServerFailed) {
      try CodexAppServerTransport.writeRequest(Data("request\n".utf8), to: pipe.fileHandleForWriting)
    }
  }

  @Test("A CLI that exits without a reply fails before the request deadline")
  func earlyExitDoesNotWaitForDeadline() {
    let process = shell("IFS= read -r request || exit 1\nexit 0")
    let start = ContinuousClock.now
    #expect(throws: RateLimitFetchError.appServerFailed) {
      try CodexAppServerTransport.exchange(Data("request\n".utf8), with: process, timeout: 10)
    }
    #expect(start.duration(to: .now) < .seconds(5))
  }

  @Test("A failed CLI exits promptly even when another process holds stdout open")
  func failedChildDoesNotWaitForInheritedOutput() {
    let process = shell(
      """
      IFS= read -r request || exit 1
      /bin/sleep 3 &
      exit 42
      """)
    let start = ContinuousClock.now
    #expect(throws: RateLimitFetchError.appServerFailed) {
      try CodexAppServerTransport.exchange(Data("request\n".utf8), with: process, timeout: 10)
    }
    #expect(start.duration(to: .now) < .seconds(2.5))
  }

  @Test("The same deadline covers both a delayed reply and process termination")
  func exchangeUsesASingleDeadline() {
    let process = shell(
      """
      IFS= read -r request || exit 1
      /bin/sleep 1
      printf '%s\n' '{"id":2,"result":{}}'
      exec /bin/sleep 10
      """)
    let start = ContinuousClock.now
    #expect(throws: RateLimitFetchError.appServerFailed) {
      try CodexAppServerTransport.exchange(Data("request\n".utf8), with: process, timeout: 2)
    }
    #expect(start.duration(to: .now) < .seconds(2.8))
  }

  @Test("The normal CLI entry point separates a valid quota response from a sign-in error")
  func cliConnectionFlow() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let executable = directory.appending(path: "codex")
    let script = #"""
      #!/bin/sh
      [ "$1 $2" = "app-server --stdio" ] || exit 1
      IFS= read -r initialize || exit 2
      IFS= read -r initialized || exit 3
      IFS= read -r usage || exit 4
      case "$initialize $initialized $usage" in
        *'"method":"initialize"'*'"method":"initialized"'*'"method":"account/rateLimits/read"'*) ;;
        *) exit 5 ;;
      esac
      printf '%s\n' '{"id":1,"result":{"userAgent":"codex-cli/0.172.0"}}'
      if [ "$FIXTURE_AUTH" = "chatgpt" ]; then
        printf '%s\n' '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":42,"windowDurationMins":10080}}}}'
      else
        printf '%s\n' '{"id":2,"error":{"code":-32600,"message":"chatgpt authentication required to read rate limits"}}'
      fi
      if IFS= read -r unexpected; then exit 6; fi
      exit 0
      """#
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

    let chatGPTCLI = CodexCLI(executable: executable, environment: ["FIXTURE_AUTH": "chatgpt"])
    let usage = try CodexRateLimitClient.readUsage(using: chatGPTCLI)
    #expect(usage.usageWindow.usedPercent == 42)
    #expect(usage.cliVersion == "0.172.0")

    let apiKeyCLI = CodexCLI(executable: executable, environment: ["FIXTURE_AUTH": "api-key"])
    #expect(throws: RateLimitFetchError.chatGPTLoginRequired) {
      try CodexRateLimitClient.readUsage(using: apiKeyCLI)
    }
  }

  private func shell(_ script: String) -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    return process
  }
}

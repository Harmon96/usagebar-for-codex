import Darwin
import Foundation

enum RateLimitFetchError: LocalizedError, Equatable, Sendable {
  case codexExecutableNotFound
  case appServerFailed
  case chatGPTLoginRequired
  case invalidResponse
  case usageWindowNotFound

  var errorDescription: String? {
    switch self {
    case .codexExecutableNotFound:
      return "Codex CLI를 찾을 수 없습니다."
    case .appServerFailed:
      return "Codex 사용량 조회에 실패했습니다."
    case .chatGPTLoginRequired:
      return "Codex 한도를 보려면 터미널에서 ChatGPT 계정으로 로그인해 주세요."
    case .invalidResponse:
      return "Codex 사용량 응답을 해석할 수 없습니다."
    case .usageWindowNotFound:
      return "기간을 확인할 수 있는 사용량 창을 찾을 수 없습니다."
    }
  }
}

enum CodexAppServerTransport {
  static func exchange(_ request: Data, with process: Process, timeout: TimeInterval = 15) throws -> Data {
    let input = Pipe()
    let writer = input.fileHandleForWriting
    let output = Pipe()
    let reader = output.fileHandleForReading
    let buffer = RateLimitOutput()
    let didExit = DispatchSemaphore(value: 0)
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.terminationHandler = { exited in
      if exited.terminationStatus != 0 { buffer.fail() }
      didExit.signal()
    }
    reader.readabilityHandler = { handle in
      buffer.append(handle.availableData)
    }
    defer {
      reader.readabilityHandler = nil
      try? writer.close()
      if process.isRunning { process.terminate() }
    }

    let deadline = DispatchTime.now() + timeout
    try process.run()
    try writeRequest(request, to: writer)
    guard buffer.ready.wait(timeout: deadline) == .success, let response = buffer.response else {
      throw RateLimitFetchError.appServerFailed
    }

    try writer.close()
    guard didExit.wait(timeout: deadline) == .success, process.terminationStatus == 0 else {
      throw RateLimitFetchError.appServerFailed
    }
    return response
  }

  static func writeRequest(_ request: Data, to handle: FileHandle) throws {
    // The CLI can exit before it reads stdin. Convert a closed pipe into a recoverable write error.
    guard fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
      throw RateLimitFetchError.appServerFailed
    }
    do {
      try handle.write(contentsOf: request)
    } catch {
      throw RateLimitFetchError.appServerFailed
    }
  }
}

private final class RateLimitOutput: @unchecked Sendable {
  private struct ResponseHeader: Decodable {
    let id: Int?
  }

  let ready = DispatchSemaphore(value: 0)
  private let lock = NSLock()
  private var output = Data()
  private var lineStart = 0
  private var finished = false
  private var responseData: Data?

  var response: Data? { lock.withLock { responseData } }

  func append(_ data: Data) {
    lock.withLock {
      guard !finished else { return }
      output.append(data)
      while let lineEnd = output[lineStart...].firstIndex(of: 0x0A) {
        if isRateLimitResponse(output[lineStart..<lineEnd]) {
          finish(with: output[0...lineEnd])
          return
        }
        lineStart = lineEnd + 1
      }
      if data.isEmpty {
        finish(with: isRateLimitResponse(output[lineStart...]) ? output : nil)
      }
    }
  }

  func fail() {
    lock.withLock {
      if !finished { finish(with: nil) }
    }
  }

  private func isRateLimitResponse(_ line: Data) -> Bool {
    (try? JSONDecoder().decode(ResponseHeader.self, from: line))?.id == 2
  }

  private func finish(with response: Data?) {
    responseData = response
    finished = true
    ready.signal()
  }
}

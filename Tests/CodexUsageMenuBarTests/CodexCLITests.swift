import Foundation
import Testing

@testable import CodexUsageMenuBar

struct CodexCLITests {
  @Test func finderCanLaunchAnNvmNpmShimWithItsMatchingNode() throws {
    try withTemporaryHome { home in
      let versions = home.appending(path: ".nvm/versions/node")
      let older = versions.appending(path: "v9.9.0/bin")
      let selected = versions.appending(path: "v22.10.0/bin")
      let partial = versions.appending(path: "v24.0.0/bin")
      let package = home.appending(path: "npm package")
      try makeExecutable(in: package, named: "codex.js", content: "#!/usr/bin/env node\n")
      for bin in [older, selected, partial] {
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
          at: bin.appending(path: "codex"), withDestinationURL: package.appending(path: "codex.js"))
      }
      try makeExecutable(in: older, named: "node", content: "#!/bin/sh\nexit 1\n")
      try makeExecutable(in: selected, named: "node", content: "#!/bin/sh\nprintf 'matching node'\n")

      let resolved = CodexCLI.resolve(preferredPath: nil, home: home, environment: [:], systemBinaryDirectories: [])
      let cli = try #require(resolved)
      #expect(cli.executable == selected.appending(path: "codex"))
      #expect(cli.environment["PATH"]?.split(separator: ":").first == selected.path[...])

      let process = Process()
      let output = Pipe()
      process.executableURL = cli.executable
      process.environment = cli.environment
      process.standardOutput = output
      try process.run()
      process.waitUntilExit()
      #expect(process.terminationStatus == 0)
      let result = output.fileHandleForReading.readDataToEndOfFile()
      #expect(String(decoding: result, as: UTF8.self) == "matching node")
    }
  }

  @Test func keepsCommonAndInheritedPathsAheadOfNvmFallback() throws {
    try withTemporaryHome { home in
      let common = home.appending(path: ".local/bin")
      let system = home.appending(path: "System bin")
      let inherited = home.appending(path: "Active shell bin")
      let nvm = home.appending(path: "Custom NVM")
      let nvmBin = nvm.appending(path: "versions/node/v20.1.0/bin")
      for bin in [common, system, inherited, nvmBin] {
        try makeExecutable(in: bin, named: "codex")
      }
      try makeExecutable(in: nvmBin, named: "node")

      let environment = ["PATH": inherited.path, "NVM_DIR": nvm.path, "KEEP_ME": "present"]
      for bin in [common, system, inherited, nvmBin] {
        let cli = try #require(
          CodexCLI.resolve(
            preferredPath: nil, home: home, environment: environment, systemBinaryDirectories: [system]))
        let executable = bin.appending(path: "codex")
        #expect(cli.executable == executable)
        #expect(cli.environment["KEEP_ME"] == "present")
        #expect(cli.environment["HOME"] == home.path)
        try FileManager.default.removeItem(at: executable)
      }
      #expect(
        CodexCLI.resolve(
          preferredPath: nil, home: home, environment: environment, systemBinaryDirectories: [system]) == nil)
    }
  }

  @Test func finderFindsNodeThroughACommonBinLinkToAnNvmLauncher() throws {
    try withTemporaryHome { home in
      let bin = home.appending(path: ".nvm/versions/node/v22.10.0/bin")
      let common = home.appending(path: ".local/bin")
      let launcher = common.appending(path: "codex")
      try makeExecutable(in: bin, named: "node", content: "#!/bin/sh\nprintf 'linked node'\n")
      try makeExecutable(
        in: bin.deletingLastPathComponent().appending(path: "lib"), named: "codex.js",
        content: "#!/usr/bin/env node\n")
      try FileManager.default.createSymbolicLink(
        atPath: bin.appending(path: "codex").path, withDestinationPath: "../lib/codex.js")
      try FileManager.default.createDirectory(at: common, withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(
        atPath: launcher.path, withDestinationPath: "../../.nvm/versions/node/v22.10.0/bin/codex")

      let cli = try #require(
        CodexCLI.resolve(
          preferredPath: nil, home: home, environment: ["PATH": "/usr/bin:/bin"],
          systemBinaryDirectories: []))
      #expect(cli.executable == launcher)
      #expect(cli.environment["PATH"]?.split(separator: ":").first == bin.path[...])

      let process = Process()
      let output = Pipe()
      process.executableURL = cli.executable
      process.environment = cli.environment
      process.standardOutput = output
      try process.run()
      process.waitUntilExit()
      #expect(process.terminationStatus == 0)
      #expect(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "linked node")
    }
  }

  @Test func acceptsAnExplicitExecutableWithSpacesAndRejectsDirectories() throws {
    try withTemporaryHome { home in
      let common = home.appending(path: ".local/bin")
      let custom = home.appending(path: "Tools with spaces")
      try makeExecutable(in: common, named: "codex")
      try makeExecutable(in: custom, named: "codex")
      let explicit = custom.appending(path: "codex")

      let cli = try #require(
        CodexCLI.resolve(
          preferredPath: explicit.path + "\n", home: home, environment: ["PATH": ""], systemBinaryDirectories: []))
      #expect(cli.executable == explicit)
      #expect(cli.environment["PATH"]?.split(separator: ":").first == custom.path[...])
      #expect(CodexCLI.validatedExecutable(at: custom.path) == nil)
      #expect(CodexCLI.validatedExecutable(at: "./codex") == nil)
      #expect(
        CodexCLI.resolve(
          preferredPath: custom.path, home: home, environment: [:], systemBinaryDirectories: []) == nil)
    }
  }

  private func withTemporaryHome(_ work: (URL) throws -> Void) throws {
    let home = FileManager.default.temporaryDirectory.standardizedFileURL.appending(path: "Codex CLI \(UUID())")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try work(home)
  }

  private func makeExecutable(in directory: URL, named name: String, content: String = "#!/bin/sh\n") throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appending(path: name)
    try Data(content.utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
  }
}

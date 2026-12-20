import Foundation

struct CodexCLI {
  static let executablePathPreferenceKey = "codexExecutablePath"

  let executable: URL
  let environment: [String: String]

  static func resolve(
    preferredPath: String?,
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    systemBinaryDirectories: [URL] = [
      URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin"),
    ]
  ) -> Self? {
    let commonDirectories =
      [home.appending(path: ".hermes/node/bin"), home.appending(path: ".local/bin")]
      + systemBinaryDirectories
    let inheritedPath = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
    let commandDirectories = commonDirectories + inheritedPath.map { URL(fileURLWithPath: $0) }
    let executable: URL?
    if let preferredPath, !preferredPath.isEmpty {
      executable = validatedExecutable(at: preferredPath)
    } else {
      executable =
        commandDirectories.lazy.compactMap { validatedExecutable(at: $0.appending(path: "codex").path) }.first
        ?? nvmCodex(home: home, nvmDirectory: environment["NVM_DIR"])
    }
    guard let executable else { return nil }

    // npm's CLI launcher uses /usr/bin/env node. Keep the selected Node installation ahead of other ones.
    let executableDirectory = executable.deletingLastPathComponent()
    let nodeDirectory = nodeDirectory(forLauncher: executable) ?? executableDirectory
    let fallbackPath = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    let path =
      [nodeDirectory.path, executableDirectory.path] + commonDirectories.map(\.path)
      + (inheritedPath.isEmpty ? fallbackPath : inheritedPath)
    var seen = Set<String>()
    var launchEnvironment = environment
    launchEnvironment["PATH"] = path.filter { seen.insert($0).inserted }.joined(separator: ":")
    launchEnvironment["HOME"] = home.path
    return Self(executable: executable, environment: launchEnvironment)
  }

  static func validatedExecutable(at path: String) -> URL? {
    let expandedPath = (path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
    guard expandedPath.hasPrefix("/") else { return nil }
    let executable = URL(fileURLWithPath: expandedPath).standardizedFileURL
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: executable.path, isDirectory: &isDirectory), !isDirectory.boolValue,
      FileManager.default.isExecutableFile(atPath: executable.path)
    else { return nil }
    return executable
  }

  private static func nodeDirectory(forLauncher executable: URL) -> URL? {
    var launcher = executable
    var visited = Set<URL>()
    while visited.insert(launcher).inserted {
      let directory = launcher.deletingLastPathComponent()
      if validatedExecutable(at: directory.appending(path: "node").path) != nil { return directory }
      guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: launcher.path) else { break }
      launcher = URL(fileURLWithPath: target, relativeTo: directory).standardizedFileURL
    }
    return nil
  }

  private static func nvmCodex(home: URL, nvmDirectory: String?) -> URL? {
    let root =
      nvmDirectory.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
      ?? home.appending(path: ".nvm")
    let versions =
      (try? FileManager.default.contentsOfDirectory(
        at: root.appending(path: "versions/node"), includingPropertiesForKeys: nil
      )) ?? []
    let newestFirst = versions.filter { version in
      let name = version.lastPathComponent
      let components = name.dropFirst().split(separator: ".", omittingEmptySubsequences: false)
      return name.hasPrefix("v") && components.count == 3 && components.allSatisfy { Int($0) != nil }
    }.sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }

    return newestFirst.lazy.compactMap { version -> URL? in
      let bin = version.appending(path: "bin")
      guard validatedExecutable(at: bin.appending(path: "node").path) != nil else { return nil }
      return validatedExecutable(at: bin.appending(path: "codex").path)
    }.first
  }
}

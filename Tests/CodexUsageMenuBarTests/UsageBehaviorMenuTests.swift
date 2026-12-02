import AppKit
import Foundation
import Testing

@testable import CodexUsageMenuBar

@Suite("Usage menu settings and quota")
@MainActor
struct UsageBehaviorMenuTests {
  @Test("Changing menu preferences replaces unsupported values and survives relaunch")
  func savesPreferences() throws {
    let suite = "UsageBehaviorMenuTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("removed-policy", forKey: "refreshPolicy")
    defaults.set("removed-mode", forKey: "menuBarDisplayMode")

    let store = UsageStore(userDefaults: defaults, automaticallyRefresh: false)
    #expect(store.refreshPolicy == .fiveMinutes)
    #expect(store.menuBarDisplayMode == .full)
    store.setRefreshPolicy(.adaptive)
    store.setMenuBarDisplayMode(.gaugeOnly)

    let reopened = UsageStore(userDefaults: defaults, automaticallyRefresh: false)
    #expect(reopened.refreshPolicy == .adaptive)
    #expect(reopened.menuBarDisplayMode == .gaugeOnly)
  }

  @Test("Adaptive refresh speeds up on changes while manual intervals stay fixed")
  func refreshIntervals() {
    #expect(RefreshPolicy.adaptive.interval(usageChanged: false) == 300)
    #expect(RefreshPolicy.adaptive.interval(usageChanged: true) == 60)
    let fixed: [(RefreshPolicy, TimeInterval)] = [
      (.oneMinute, 60), (.twoMinutes, 120), (.fiveMinutes, 300), (.fifteenMinutes, 900),
    ]
    for (policy, interval) in fixed {
      #expect(policy.interval(usageChanged: true) == interval)
      #expect(policy.interval(usageChanged: false) == interval)
    }
  }

  @Test("Opening the menu requests old quotas while preserving them during refresh")
  func refreshesOldQuotaOnMenuOpen() async throws {
    let suite = "UsageBehaviorMenuTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let yesterday = Date.now.addingTimeInterval(-86_400)
    let stale = PersistedUsageSnapshot(
      windowDurationMins: 300, remainingPercentage: 19, lastRefreshedAt: yesterday, resetAt: nil,
      paceDescription: "", planType: nil, cliVersion: nil, availableResetCredits: 0, nearestResetCreditExpiry: nil,
      modelSpecificLimits: [])
    defaults.set(try JSONEncoder().encode(stale), forKey: "persistedUsageSnapshot")
    let new = CodexUsageSnapshot(
      usageWindow: .init(usedPercent: 5, windowDurationMins: 10_080, resetsAt: nil), planType: nil,
      cliVersion: nil, availableResetCredits: 0, nearestResetCreditExpiry: nil, modelSpecificLimits: [])
    let store = UsageStore(userDefaults: defaults, fetchUsage: { .success(new) }, automaticallyRefresh: false)

    #expect(store.shouldRefreshOnMenuOpen)
    let task = try #require(store.refreshUsage())
    #expect(store.remainingPercentage == 19)
    #expect(store.dataStatus == .stale)
    #expect(!store.shouldRefreshOnMenuOpen)
    await task.value
    #expect(store.dataStatus == .live)
    #expect(store.remainingPercentage == 95)
    #expect(!store.shouldRefreshOnMenuOpen)
  }

  @Test("Reset credits and both reward windows reach the menu from the CLI", arguments: [1, 5])
  func appliesResetCreditsAndRewardWindows(reportedCount: Int) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let executable = directory.appending(path: "codex")
    let script = #"""
      #!/bin/sh
      [ "$1 $2" = "app-server --stdio" ] || exit 1
      for part in init notification quota; do IFS= read -r request || exit 1; done
      printf '%s\n' "$QUOTA_REPLY"
      """#
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let reply = """
      {"id":2,"result":{"rateLimits":{
      "primary":{"usedPercent":100,"windowDurationMins":300},"secondary":{"usedPercent":65,"windowDurationMins":10080}},
      "rateLimitResetCredits":{"availableCount":\(reportedCount),"credits":[
      {"status":"spent","expiresAt":1800000000},{"status":"available","expiresAt":1800000300},
      {"status":"available","expiresAt":1800000200},{"status":"available"}]}}}
      """.split(separator: "\n").joined()
    let cli = CodexCLI(executable: executable, environment: ["QUOTA_REPLY": reply])
    let snapshot = try CodexRateLimitClient.readUsage(using: cli)

    let suite = "UsageBehaviorMenuTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let menu = UsageStore(userDefaults: defaults, fetchUsage: { .success(snapshot) }, automaticallyRefresh: false)
    var delivered: [RateLimitWindow] = []
    menu.onLiveRateLimits = { windows, _ in delivered = windows }
    let task = try #require(menu.refreshUsage())
    await task.value

    #expect(menu.remainingPercentage == 35)
    #expect(menu.availableResetCredits == max(3, reportedCount))
    #expect(menu.nearestResetCreditExpiry == Date(timeIntervalSince1970: 1_800_000_200))
    #expect(delivered.compactMap(\.windowDurationMins) == [300, 10_080])
    #expect(delivered.map(\.usedPercent) == [100, 65])
  }

  @Test("A pasted gauge color retains its RGB channels")
  func convertsGaugeHex() throws {
    let pasted = " \n#a03bFc\t"
    #expect(GaugeColor.normalized(pasted) == "A03BFC")
    let color = try #require(GaugeColor.color(hex: pasted))
    let rgb = try #require(NSColor(color).usingColorSpace(.sRGB))
    #expect(Int((rgb.redComponent * 255).rounded()) == 160)
    #expect(Int((rgb.greenComponent * 255).rounded()) == 59)
    #expect(Int((rgb.blueComponent * 255).rounded()) == 252)
  }

  @Test(
    "Malformed or incomplete gauge colors cannot replace a valid color",
    arguments: ["", "123", "abcd1234", "#0G12AF", "ＡＡ００ＦＦ"])
  func rejectsInvalidGaugeHex(_ input: String) {
    #expect(GaugeColor.normalized(input) == nil)
    #expect(GaugeColor.color(hex: input) == nil)
  }
}

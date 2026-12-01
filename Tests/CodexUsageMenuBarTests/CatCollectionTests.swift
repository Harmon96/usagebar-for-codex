import Foundation
import SQLite3
import Testing

@testable import CodexUsageMenuBar

@MainActor
struct CatCollectionTests {
  @Test func collectionStartsAutomaticallyAndRemembersWhenPaused() {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    #expect(store.enabled)
    #expect(store.state.phase == .box)
    #expect(store.state.display == .catAndPercentage)
    #expect(store.state.startedAt == now)
    #expect(store.state.providerStart[CatProvider.codex.rawValue] == now)

    let later = now.addingTimeInterval(60)
    let reopened = CatCollectionStore(directory: folder)
    reopened.startOnFirstLaunch(at: later)
    #expect(reopened.state.providerStart[CatProvider.codex.rawValue] == now)

    reopened.setEnabled(false)
    let paused = CatCollectionStore(directory: folder)
    paused.startOnFirstLaunch(at: later)
    #expect(!paused.enabled)
    #expect(paused.state.startedAt == now)
  }

  @Test func firstLaunchRecoversAnInterruptedEmptyDatabase() throws {
    let now = Date()
    for bootstrap in ["zero byte", "pristine SQLite", "schema only"] {
      let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let path = folder.appending(path: "collection.sqlite")
      switch bootstrap {
      case "zero byte":
        try Data().write(to: path)
      case "pristine SQLite":
        var pointer: OpaquePointer?
        defer { sqlite3_close(pointer) }
        let opened = sqlite3_open(path.path, &pointer)
        try #require(opened == SQLITE_OK)
        let vacuumed = sqlite3_exec(pointer, "VACUUM", nil, nil, nil)
        try #require(vacuumed == SQLITE_OK)
      default:
        _ = try CatDatabase(url: path, create: true)
      }

      let store = CatCollectionStore(directory: folder)
      store.startOnFirstLaunch(at: now)
      #expect(store.error == nil)
      #expect(store.enabled)
      #expect(store.state.startedAt == now)
      let reopened = CatCollectionStore(directory: folder)
      #expect(reopened.state.startedAt == now)
    }
  }

  @Test func interruptedEmptyDatabasePrefersABackupAndInvalidSavesArePreserved() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let backups = folder.appending(path: "Backups")
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appending(path: "collection.sqlite")
    let backup = try CatDatabase(url: backups.appending(path: "manual.sqlite"), create: true)
    let now = Date()
    var previous = CatCollectionState()
    previous.enable(at: now.addingTimeInterval(-100), includeClaude: false)
    previous.enabled = false
    previous.coins = 19
    try backup.save(previous)
    try Data().write(to: path)
    let restored = CatCollectionStore(directory: folder)
    restored.startOnFirstLaunch(at: now)
    #expect(restored.error == nil)
    #expect(restored.state.coins == 19)
    #expect(!restored.enabled)

    let orphaned = folder.appending(path: "Orphaned")
    try FileManager.default.createDirectory(at: orphaned, withIntermediateDirectories: true)
    let orphanedPath = orphaned.appending(path: "collection.sqlite")
    let ledger = try CatDatabase(url: orphanedPath, create: true)
    _ = try ledger.credit(id: "existing-usage", total: 50)
    let original = try Data(contentsOf: orphanedPath)
    let invalid = CatCollectionStore(directory: orphaned)
    invalid.startOnFirstLaunch(at: now)
    invalid.setEnabled(true)
    #expect(invalid.error != nil)
    #expect(!invalid.enabled)
    let unchanged = try Data(contentsOf: orphanedPath)
    #expect(unchanged == original)

    let corrupt = folder.appending(path: "Corrupt")
    try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
    let corruptPath = corrupt.appending(path: "collection.sqlite")
    let malformed = Data("invalid SQLite fixture".utf8)
    try malformed.write(to: corruptPath)
    let rejected = CatCollectionStore(directory: corrupt)
    rejected.startOnFirstLaunch(at: now)
    rejected.setEnabled(true)
    #expect(rejected.error != nil)
    #expect(!rejected.enabled)
    let stillMalformed = try Data(contentsOf: corruptPath)
    #expect(stillMalformed == malformed)
  }

  @Test func existingHermesSessionsCreditOnlyNewDeltasAcrossRestartsAndActivation() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let date = Date(timeIntervalSince1970: 1_795_000_000)
    let oldDate = date.addingTimeInterval(-60)
    let path = folder.appending(path: "collection.sqlite")
    let disk = try CatDatabase(url: path, create: true)
    var state = CatCollectionState()
    state.providers = [.hermes]
    state.enable(at: date, includeClaude: false)
    try disk.save(state)

    func batch(_ existing: Int64, _ emptyAtStart: Int64) -> [CatProvider: CatUsageBatch] {
      [
        .hermes: .init(
          samples: [
            .init(id: "old", date: oldDate, tokens: existing, costUSD: 0.7),
            .init(id: "zero", date: oldDate, tokens: emptyAtStart),
            .init(id: "new", date: date, tokens: 100_000, costUSD: 0.1),
          ], status: nil)
      ]
    }

    let first = CatCollectionStore(directory: folder)
    await first.apply(batch(1_200_000, 0), now: date)
    #expect(first.state.coins == 0)
    #expect(first.state.progress == 100_000)

    let next = CatCollectionStore(directory: folder)
    let tomorrow = date.addingTimeInterval(86_400)
    await next.apply(batch(2_100_000, 100_000), now: tomorrow)
    await next.apply(batch(2_100_000, 100_000), now: tomorrow)
    #expect(next.state.coins == 1)
    #expect(next.state.daily.last?.tokens == 1_000_000)
    #expect(next.state.daily.last?.costUSD == nil)

    next.setEnabled(false)
    await next.apply(batch(3_100_000, 100_000), now: tomorrow.addingTimeInterval(15))
    #expect(next.state.coins == 1)
    let resumed = tomorrow.addingTimeInterval(30)
    var paused = try disk.load()
    paused.enable(at: resumed, includeClaude: false)
    try disk.save(paused)
    let afterPause = CatCollectionStore(directory: folder)
    await afterPause.apply(batch(3_100_000, 100_000), now: resumed)
    #expect(afterPause.state.coins == 1)
    await afterPause.apply(batch(4_100_000, 100_000), now: resumed.addingTimeInterval(60))
    #expect(afterPause.state.coins == 2)
    #expect(afterPause.state.daily.last?.tokens == 2_000_000)
  }

  @Test func growthCarriesOverflowAndRegistersEachDiscovery() throws {
    var state = CatCollectionState()
    var random = SystemRandomNumberGenerator()
    let now = Date()
    state.nextBox = .rare
    state.grow(500_000, at: now, using: &random)

    let discovered = try #require(state.active)
    let kind = try #require(CatCatalog.kind(discovered.kindID))
    #expect(kind.rarity == .rare || kind.rarity == .special)
    #expect(state.phase == .kitten)
    #expect(state.pets.count == 1)

    state.grow(7_250_000, at: now, using: &random)
    #expect(state.phase == .box)
    #expect(state.progress == 250_000)
    #expect(state.pets.first?.settledAt == now)
    #expect(state.activeID == nil)
    #expect(CatCatalog.all.count == 102)
    #expect(Set(CatCatalog.all.map(\.id)).count == 102)
  }

  @Test func repeatedUsageAndLimitSnapshotsCreditOnce() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let path = folder.appending(path: "collection.sqlite")
    let store = try seededStore(in: folder, at: now)
    let batch = CatUsageBatch(
      samples: [
        .init(id: "old", date: now.addingTimeInterval(-1), tokens: 5_000_000),
        .init(id: "one", date: now, tokens: 1_000_000, costUSD: 0.25),
        .init(id: "two", date: now, tokens: 250_000, estimated: true, costUSD: 1, costEstimated: true),
      ], status: nil)
    await store.apply([.codex: batch], now: now)
    await store.apply([.codex: batch], now: now)
    #expect(store.state.coins == 1)
    #expect(store.state.progress == 750_000)
    #expect(store.state.daily.first?.tokens == 1_250_000)
    #expect(store.state.daily.first?.recordedCostUSD == 0.25)
    #expect(store.state.daily.first?.estimatedCostUSD == 1)

    let outOfRange = Date(timeIntervalSince1970: TimeInterval(Int64.max))
    store.observeLimit(.codex, minutes: 300, used: 100, resetsAt: outOfRange, receivedAt: now)
    #expect(store.state.inventory[CatItem.treat.rawValue, default: 0] == 0)

    let reset = now.addingTimeInterval(3_600)
    store.observeLimit(.codex, minutes: 300, used: 100, resetsAt: reset, receivedAt: now)
    store.observeLimit(.codex, minutes: 300, used: 100, resetsAt: reset, receivedAt: now)
    store.observeLimit(.codex, minutes: 10080, used: 100, resetsAt: reset, receivedAt: now)
    #expect(store.state.inventory[CatItem.treat.rawValue] == 4)
    let reloaded = CatCollectionStore(directory: folder)
    await reloaded.apply([.codex: batch], now: now)
    #expect(reloaded.state.coins == 1)
    #expect(reloaded.state.progress == 750_000)
    let reopened = try CatDatabase(url: path, create: false)
    #expect(try reopened.load().daily.first?.estimatedTokens == 250_000)
  }

  @Test func backupPreservesLedgerAndSaveTransactionRollsBack() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let disk = try CatDatabase(url: folder.appending(path: "collection.sqlite"), create: true)

    do {
      try disk.transaction {
        _ = try disk.credit(id: "event", total: 900)
        throw CatSaveError.invalidSave
      }
    } catch CatSaveError.invalidSave {
      // The usage marker and state must both roll back.
    }

    try disk.transaction {
      #expect(try disk.credit(id: "event", total: 900) == 900)
      try disk.save(CatCollectionState())
    }
    let backupURL = folder.appending(path: "backup.sqlite")
    try disk.export(to: backupURL)
    let backup = try CatDatabase(url: backupURL, create: false)
    #expect(try backup.load().phase == .box)
    #expect(try backup.credit(id: "event", total: 900) == 0)
    #expect(try backup.credit(id: "event", total: 950) == 50)
  }

  @Test func shopFeedsCurrentCatAndRestoreKeepsNameAndPin() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = try seededStore(in: folder, at: now)
    let batches: [CatProvider: CatUsageBatch] = [
      .codex: .init(samples: [.init(id: "large-turn", date: now, tokens: 8_000_000)], status: nil)
    ]
    await store.apply(batches, now: now)
    let current = try #require(store.state.active)
    #expect(store.state.pets.count == 2)
    #expect(store.state.coins == 8)

    store.buy(.treat, count: 2)
    #expect(store.state.coins == 4)
    store.use(.treat, count: 2)
    #expect(store.state.inventory[CatItem.treat.rawValue] == 0)
    #expect(store.state.progress == 1_000_000)
    store.setDifficulty(50)
    #expect(store.state.progress == 500_000)
    store.rename(current.id, to: "우유")
    store.pin(current.id)
    store.setEnabled(false)

    let backup = folder.appending(path: "named.sqlite")
    store.export(to: backup)
    store.rename(current.id, to: "이름 변경")
    store.pin(nil)
    store.restore(from: backup)
    #expect(store.error == nil)
    #expect(store.displayedCat?.name == "우유")
    #expect(store.state.pinnedID == current.id)
    #expect(store.state.coins == 4)
  }

  @Test func staleStoreCannotSpendTheSameTreatTwice() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = try seededStore(in: folder, at: now)
    await store.apply(
      [.codex: .init(samples: [.init(id: "turn", date: now, tokens: 2_000_000)], status: nil)], now: now)
    store.buy(.treat, count: 1)
    let second = CatCollectionStore(directory: folder)
    store.use(.treat, count: 1)
    second.use(.treat, count: 1)
    #expect(second.state.phase == .adult)
    #expect(second.state.progress == 0)
    #expect(second.state.inventory[CatItem.treat.rawValue] == 0)
  }

  @Test func retiredAdultRemainsAdultAfterReopeningTheCollection() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = try seededStore(in: folder, at: now)
    await store.apply(
      [.codex: .init(samples: [.init(id: "turn", date: now, tokens: 5_000_000)], status: nil)], now: now)
    let cat = try #require(store.state.active)
    #expect(store.state.phase == .adult)
    store.pin(cat.id)
    store.buy(.normalBox, count: 1)
    store.use(.normalBox, count: 1)
    let reopened = CatCollectionStore(directory: folder)
    #expect(reopened.state.phase == .box)
    #expect(reopened.displayedCat?.id == cat.id)
    #expect(reopened.displayedCat?.settledAt == nil)
    #expect(reopened.displayedCatIsAdult)
  }

  @Test func cumulativeCostsUseTheLatestAmountAndProvenance() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = try seededStore(in: folder, at: now)
    for (tokens, cost, estimated) in [(100, 0.1, true), (200, 0.25, true), (200, 0.3, false)] {
      let sample = CatUsageSample(
        id: "session", date: now, tokens: Int64(tokens), costUSD: cost, costEstimated: estimated)
      await store.apply([.codex: .init(samples: [sample], status: nil)], now: now)
    }
    let day = try #require(store.state.daily.first)
    #expect(day.tokens == 200)
    #expect(day.recordedCostUSD == 0.3)
    #expect(abs(day.estimatedCostUSD ?? 0) < 0.00001)
  }

  private func seededStore(in folder: URL, at date: Date) throws -> CatCollectionStore {
    let disk = try CatDatabase(url: folder.appending(path: "collection.sqlite"), create: true)
    var state = CatCollectionState()
    state.enabled = true
    state.startedAt = date
    state.providerStart[CatProvider.codex.rawValue] = date
    try disk.save(state)
    return CatCollectionStore(directory: folder)
  }
}

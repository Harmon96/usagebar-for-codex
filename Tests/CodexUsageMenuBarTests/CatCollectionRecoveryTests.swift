import Foundation
import SQLite3
import Testing

@testable import CodexUsageMenuBar

@MainActor
struct CatCollectionRecoveryTests {
  @Test func aMissingCurrentFileRecoversTheNewestUsableBackup() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let backups = folder.appending(path: "Backups")
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let started = now.addingTimeInterval(-3_600)
    let valid = backups.appending(path: "previous.sqlite")
    try makeBackup(at: valid, started: started, progress: 19)
    let invalid = backups.appending(path: "newest.sqlite")
    try Data("not a database".utf8).write(to: invalid)
    try FileManager.default.setAttributes([.modificationDate: started], ofItemAtPath: valid.path)
    try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: invalid.path)

    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    #expect(store.error == nil)
    #expect(store.state.progress == 19)
    #expect(store.state.startedAt == started)
    #expect(!store.enabled)

    let reopened = CatCollectionStore(directory: folder)
    #expect(reopened.state.progress == 19)
    #expect(reopened.state.startedAt == started)
  }

  @Test func aMissingCurrentFileWithUnreadableBackupsStaysInRecovery() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let backups = folder.appending(path: "Backups")
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let backup = backups.appending(path: "unreadable.sqlite")
    let original = Data("unreadable fixture".utf8)
    try original.write(to: backup)

    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch()
    store.setEnabled(true)
    #expect(store.error != nil)
    #expect(!store.enabled)
    #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "collection.sqlite").path))
    #expect(try Data(contentsOf: backup) == original)
  }

  @Test(arguments: [
    "DROP TABLE credited_costs; CREATE TABLE credited_costs (id TEXT PRIMARY KEY, amount REAL)",
    "DROP TABLE credited_costs; CREATE TABLE credited_costs (id TEXT, amount REAL, estimated INTEGER NOT NULL)",
    """
    DROP TABLE credited_costs;
    CREATE TABLE credited_costs (id TEXT PRIMARY KEY, amount REAL CHECK(amount = 0), estimated INTEGER NOT NULL)
    """,
    "CREATE TRIGGER blocked BEFORE INSERT ON credited_costs BEGIN SELECT RAISE(ABORT, 'blocked'); END",
    "INSERT INTO credited_costs VALUES ('turn', 'invalid amount', 1)",
  ])
  func incompatibleCostLedgerCannotReplaceAnActiveSave(statement: String) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let active = folder.appending(path: "collection.sqlite")
    let backup = folder.appending(path: "incoming.sqlite")
    try makeBackup(at: active, started: now, progress: 19)
    try makeBackup(at: backup, started: now, progress: 30)
    try runSQL(statement, at: backup)
    let original = try Data(contentsOf: active)
    let store = CatCollectionStore(directory: folder)

    store.restore(from: backup)
    #expect(store.error != nil)
    #expect(store.state.progress == 19)
    #expect(try Data(contentsOf: active) == original)
  }

  @Test func aBackupFromBeforeCostTrackingIsMigratedWithoutLosingTheTokenLedger() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let backups = folder.appending(path: "Backups")
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let backup = backups.appending(path: "legacy.sqlite")
    try makeBackup(at: backup, started: now, progress: 19)
    try runSQL("DROP TABLE credited_costs; INSERT INTO credits VALUES ('legacy-turn', 100)", at: backup)

    let store = CatCollectionStore(directory: folder)
    #expect(store.error == nil)
    #expect(store.state.progress == 19)
    let active = try CatDatabase(url: folder.appending(path: "collection.sqlite"), create: false)
    let sample = CatUsageSample(id: "legacy-turn", date: now, tokens: 150, costUSD: 0.3)
    let credit = try active.creditUsage(id: sample.id, sample: sample)
    #expect(credit.tokens == 50)
    #expect(abs((credit.recorded ?? 0) - 0.1) < 0.00001)
  }

  @Test(arguments: [false, true])
  func migratesLegacyCollectionsAndKeepsOldAndNewSavesIndependent(fromBackup: Bool) throws {
    let legacy = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let directory = legacy.appending(path: "v2")
    let backupDirectory = legacy.appending(path: "Backups")
    try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: legacy) }
    let source =
      fromBackup ? backupDirectory.appending(path: "manual.sqlite") : legacy.appending(path: "collection.sqlite")
    let now = Date(timeIntervalSince1970: 1_795_000_000)
    let old = try CatDatabase(url: source, create: true)
    var state = CatCollectionState()
    var random = SystemRandomNumberGenerator()
    state.enable(at: now, includeClaude: false)
    state.enabled = false
    state.grow(600_000, at: now, using: &random)
    let catID = try #require(state.activeID)
    state.pinnedID = catID
    state.pets[0].name = "도담"
    state.daily = [.init(date: now, provider: .codex, tokens: 600_000, estimatedTokens: 100)]
    try old.save(state)
    _ = try old.credit(id: "existing-turn", total: 600_000)
    let legacyRewardID = "limit:codex:300:2000000000"
    _ = try old.credit(id: legacyRewardID, total: 1)
    try runSQL(
      """
      UPDATE state SET payload = CAST(json_set(CAST(payload AS TEXT), '$.version', 1, '$.coins', 32, '$.coinRemainder', 5000,
        '$.inventory', json('{"treat":4}'), '$.shinyCharm', json('true'), '$.prices', 50, '$.nextBox', 2) AS BLOB)
      """, at: source)
    let original = try Data(contentsOf: source)

    let migrated = CatCollectionStore(directory: directory, legacyDirectory: legacy)
    #expect(migrated.error == nil)
    #expect(migrated.state.activeID == catID)
    #expect(migrated.state.pinnedID == catID)
    #expect(migrated.displayedCat?.name == "도담")
    #expect(migrated.state.progress == 100_000)
    #expect(migrated.state.daily.first?.tokens == 600_000)
    #expect(!migrated.enabled)
    let exported = legacy.appending(path: "exported.sqlite")
    migrated.export(to: exported)
    let active = directory.appending(path: "collection.sqlite")
    let removedKeys: Set<String> = ["coins", "coinRemainder", "inventory", "shinyCharm", "prices", "nextBox"]
    let sourceKeys = try payloadKeys(at: source)
    #expect(removedKeys.isSubset(of: sourceKeys))
    let usage = CatUsageSample(id: "existing-turn", date: now, tokens: 600_000)
    let reward = CatUsageSample(id: legacyRewardID, date: now, tokens: 1)
    for url in [active, exported] {
      let keys = try payloadKeys(at: url)
      #expect(removedKeys.isDisjoint(with: keys))
      let copy = try CatDatabase(url: url, create: false, readOnly: true)
      #expect(try copy.load().version == 2)
      #expect(try copy.isAlreadyCredited(id: usage.id, sample: usage, tracksCost: false))
      #expect(try !copy.isAlreadyCredited(id: reward.id, sample: reward, tracksCost: false))
    }
    #expect(try Data(contentsOf: source) == original)

    migrated.rename(catID, to: "임시")
    migrated.restore(from: source)
    #expect(migrated.error == nil)
    #expect(migrated.displayedCat?.name == "도담")
    let restoredKeys = try payloadKeys(at: active)
    #expect(removedKeys.isDisjoint(with: restoredKeys))
    migrated.rename(catID, to: "별이")
    try old.save(CatCollectionState())
    let reopened = CatCollectionStore(directory: directory, legacyDirectory: legacy)
    #expect(reopened.displayedCat?.name == "별이")
    #expect(reopened.state.progress == 100_000)
  }

  private func makeBackup(at url: URL, started: Date, progress: Int64) throws {
    let disk = try CatDatabase(url: url, create: true)
    var state = CatCollectionState()
    state.startedAt = started
    state.progress = progress
    try disk.save(state)
  }

  private func runSQL(_ sql: String, at url: URL) throws {
    var handle: OpaquePointer?
    let opened = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE, nil)
    defer { sqlite3_close(handle) }
    try #require(opened == SQLITE_OK)
    let executed = sqlite3_exec(handle, sql, nil, nil, nil)
    try #require(executed == SQLITE_OK)
  }

  private func payloadKeys(at url: URL) throws -> Set<String> {
    var handle: OpaquePointer?
    let opened = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil)
    defer { sqlite3_close(handle) }
    try #require(opened == SQLITE_OK)
    var statement: OpaquePointer?
    let prepared = sqlite3_prepare_v2(handle, "SELECT payload FROM state WHERE id=1", -1, &statement, nil)
    defer { sqlite3_finalize(statement) }
    try #require(prepared == SQLITE_OK)
    let step = sqlite3_step(statement)
    try #require(step == SQLITE_ROW)
    let bytes = try #require(sqlite3_column_blob(statement, 0))
    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
    let payload = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    return Set(payload.keys)
  }
}

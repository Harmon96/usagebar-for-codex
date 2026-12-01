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
    try makeBackup(at: valid, started: started, coins: 19)
    let invalid = backups.appending(path: "newest.sqlite")
    try Data("not a database".utf8).write(to: invalid)
    try FileManager.default.setAttributes([.modificationDate: started], ofItemAtPath: valid.path)
    try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: invalid.path)

    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    #expect(store.error == nil)
    #expect(store.state.coins == 19)
    #expect(store.state.startedAt == started)
    #expect(!store.enabled)

    let reopened = CatCollectionStore(directory: folder)
    #expect(reopened.state.coins == 19)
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
    try makeBackup(at: active, started: now, coins: 19)
    try makeBackup(at: backup, started: now, coins: 30)
    try runSQL(statement, at: backup)
    let original = try Data(contentsOf: active)
    let store = CatCollectionStore(directory: folder)

    store.restore(from: backup)
    #expect(store.error != nil)
    #expect(store.state.coins == 19)
    #expect(try Data(contentsOf: active) == original)
  }

  @Test func aBackupFromBeforeCostTrackingIsMigratedWithoutLosingTheTokenLedger() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let backups = folder.appending(path: "Backups")
    try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let backup = backups.appending(path: "legacy.sqlite")
    try makeBackup(at: backup, started: now, coins: 19)
    try runSQL("DROP TABLE credited_costs; INSERT INTO credits VALUES ('legacy-turn', 100)", at: backup)

    let store = CatCollectionStore(directory: folder)
    #expect(store.error == nil)
    #expect(store.state.coins == 19)
    let active = try CatDatabase(url: folder.appending(path: "collection.sqlite"), create: false)
    let sample = CatUsageSample(id: "legacy-turn", date: now, tokens: 150, costUSD: 0.3)
    let credit = try active.creditUsage(id: sample.id, sample: sample)
    #expect(credit.tokens == 50)
    #expect(abs((credit.recorded ?? 0) - 0.1) < 0.00001)
  }

  private func makeBackup(at url: URL, started: Date, coins: Int64) throws {
    let disk = try CatDatabase(url: url, create: true)
    var state = CatCollectionState()
    state.startedAt = started
    state.coins = coins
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
}

import Foundation
import SQLite3

enum CatSaveError: LocalizedError {
  case invalidSave
  case storage

  var errorDescription: String? {
    switch self {
    case .invalidSave: "고양이 저장 파일을 읽을 수 없습니다. 백업 파일을 선택해 복원하세요."
    case .storage: "고양이 기록을 저장하지 못했습니다. 디스크와 폴더 쓰기 권한을 확인하세요."
    }
  }
}

final class CatDatabase {
  private static let stateTable = "state (id INTEGER PRIMARY KEY CHECK(id = 1), payload BLOB NOT NULL)"
  private static let creditsTable = "credits (id TEXT PRIMARY KEY, tokens INTEGER NOT NULL)"
  private static let costsTable = "credited_costs (id TEXT PRIMARY KEY, amount REAL, estimated INTEGER NOT NULL)"
  private static let schema = [("state", stateTable), ("credits", creditsTable), ("credited_costs", costsTable)]
  // Swift does not import the compound SQLITE_IOERR_VNODE macro from sqlite3.h.
  private static let sqliteIOErrorVNode = SQLITE_IOERR | (27 << 8)
  private enum LedgerQuery: String {
    case readTokens = "SELECT tokens FROM credits WHERE id = ?"
    case writeTokens = "INSERT INTO credits VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET tokens = excluded.tokens"
    case readCost = "SELECT amount, estimated FROM credited_costs WHERE id = ?"
    case writeCost = """
      INSERT INTO credited_costs VALUES(?1, ?2, ?3)
      ON CONFLICT(id) DO UPDATE SET amount = excluded.amount, estimated = excluded.estimated
      """
  }

  private let handle: OpaquePointer
  private var ledgerStatements: [LedgerQuery: OpaquePointer] = [:]

  init(url: URL, create: Bool, readOnly: Bool = false) throws {
    var pointer: OpaquePointer?
    let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | (create ? SQLITE_OPEN_CREATE : 0)
    guard sqlite3_open_v2(url.path, &pointer, flags, nil) == SQLITE_OK, let pointer else {
      sqlite3_close(pointer)
      throw CatSaveError.storage
    }
    handle = pointer
    sqlite3_busy_timeout(handle, 2_000)
    sqlite3_exec(handle, "PRAGMA trusted_schema=OFF", nil, nil, nil)
    // Keep a single portable file for atomic replacement after validation.
    if create {
      try execute("CREATE TABLE IF NOT EXISTS \(Self.stateTable)")
      try execute("CREATE TABLE IF NOT EXISTS \(Self.creditsTable)")
    }
    if !readOnly {
      try execute("CREATE TABLE IF NOT EXISTS \(Self.costsTable)")
    }
  }

  deinit {
    for statement in ledgerStatements.values { sqlite3_finalize(statement) }
    sqlite3_close(handle)
  }

  func dataVersion() throws -> Int64 { try pragmaValue("data_version") }

  func fileWasReplaced() throws -> Bool {
    var moved: Int32 = 0
    switch sqlite3_file_control(handle, "main", SQLITE_FCNTL_HAS_MOVED, &moved) {
    case SQLITE_OK: return moved != 0
    // macOS can return this error when the original vnode was replaced.
    case Self.sqliteIOErrorVNode: return true
    default: throw CatSaveError.storage
    }
  }

  func transaction(_ body: () throws -> Void) throws {
    try execute("BEGIN IMMEDIATE")
    do {
      try body()
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  func load() throws -> CatCollectionState {
    try checkIntegrity()
    let tableCount = try countKnownTables()
    guard tableCount >= 2 else { throw CatSaveError.invalidSave }
    guard let snapshot = try currentState() else { throw CatSaveError.invalidSave }
    try validateLedgerRows(
      """
      SELECT 1 FROM credits
      WHERE typeof(id) != 'text' OR length(id) = 0 OR typeof(tokens) != 'integer' OR tokens < 0
      LIMIT 1
      """)
    // Saves from before cost tracking only have the state and token ledger.
    if tableCount == Self.schema.count {
      try validateLedgerRows(
        """
        SELECT 1 FROM credited_costs
        WHERE typeof(id) != 'text' OR length(id) = 0
           OR (amount IS NOT NULL AND (typeof(amount) NOT IN ('real', 'integer')
             OR amount < 0 OR amount > 1.7976931348623157e308))
           OR typeof(estimated) != 'integer' OR estimated NOT IN (0, 1)
        LIMIT 1
        """)
    }
    return snapshot
  }

  private func validateLedgerRows(_ sql: String) throws {
    let invalidRows = try statement(sql)
    defer { sqlite3_finalize(invalidRows) }
    guard sqlite3_step(invalidRows) == SQLITE_DONE else { throw CatSaveError.invalidSave }
  }

  func hasCredits() throws -> Bool {
    let ledger = try statement("SELECT 1 FROM credits LIMIT 1")
    defer { sqlite3_finalize(ledger) }
    switch sqlite3_step(ledger) {
    case SQLITE_ROW: return true
    case SQLITE_DONE: return false
    default: throw CatSaveError.storage
    }
  }

  func isEmptyBootstrap() throws -> Bool {
    try checkIntegrity()
    guard try pragmaValue("freelist_count") == 0, try pragmaValue("application_id") == 0,
      try pragmaValue("user_version") == 0
    else { return false }
    // An interrupted first save can leave only a prefix of the empty tables created above.
    let tableCount = try countKnownTables()
    if tableCount == 0 { return try pragmaValue("page_count") <= 1 }
    for (table, _) in Self.schema.prefix(tableCount) {
      let rows = try statement("SELECT 1 FROM \(table) LIMIT 1")
      let status = sqlite3_step(rows)
      sqlite3_finalize(rows)
      guard status == SQLITE_DONE else { return false }
    }
    return true
  }

  private func countKnownTables() throws -> Int {
    // Reject added constraints, indexes and triggers that can make a write fail even when existing rows are valid.
    let schema = try statement("SELECT name, sql FROM sqlite_schema WHERE name NOT GLOB 'sqlite_*' ORDER BY rowid")
    defer { sqlite3_finalize(schema) }
    var count = 0
    while true {
      switch sqlite3_step(schema) {
      case SQLITE_DONE: return count
      case SQLITE_ROW:
        guard Self.schema.indices.contains(count), let name = sqlite3_column_text(schema, 0),
          let sql = sqlite3_column_text(schema, 1)
        else { throw CatSaveError.invalidSave }
        let (table, definition) = Self.schema[count]
        let actualSQL = String(cString: sql).split(whereSeparator: \.isWhitespace).joined(separator: " ")
          .replacingOccurrences(of: "( ", with: "(").replacingOccurrences(of: " )", with: ")")
        guard String(cString: name) == table, actualSQL == "CREATE TABLE \(definition)" else {
          throw CatSaveError.invalidSave
        }
        count += 1
      default: throw CatSaveError.storage
      }
    }
  }

  private func checkIntegrity() throws {
    let check = try statement("PRAGMA quick_check")
    defer { sqlite3_finalize(check) }
    guard sqlite3_step(check) == SQLITE_ROW, let result = sqlite3_column_text(check, 0),
      String(cString: result) == "ok"
    else { throw CatSaveError.invalidSave }
  }

  private func pragmaValue(_ name: String) throws -> Int64 {
    let query = try statement("PRAGMA \(name)")
    defer { sqlite3_finalize(query) }
    guard sqlite3_step(query) == SQLITE_ROW else { throw CatSaveError.storage }
    return sqlite3_column_int64(query, 0)
  }

  func currentState() throws -> CatCollectionState? {
    let query = try statement("SELECT payload FROM state WHERE id = 1")
    defer { sqlite3_finalize(query) }
    let resultCode = sqlite3_step(query)
    if resultCode == SQLITE_DONE { return nil }
    guard resultCode == SQLITE_ROW, let pointer = sqlite3_column_blob(query, 0) else {
      throw CatSaveError.invalidSave
    }
    let payload = Data(bytes: pointer, count: Int(sqlite3_column_bytes(query, 0)))
    let snapshot = try JSONDecoder().decode(CatCollectionState.self, from: payload)
    try snapshot.validate()
    return snapshot
  }

  func upgradeLegacyStateIfNeeded(_ state: CatCollectionState) throws -> CatCollectionState {
    guard state.version == 1 else { return state }
    var updated = state
    try transaction {
      guard let current = try currentState() else { throw CatSaveError.invalidSave }
      updated = current
      if updated.version == 1 {
        updated.version = 2
        try save(updated)
        // These used to track one-time rewards. Provider usage history has its own keys.
        try execute("DELETE FROM credits WHERE id GLOB 'limit:*'")
      }
    }
    return updated
  }

  func save(_ state: CatCollectionState) throws {
    let query = try statement("INSERT INTO state VALUES(1, ?) ON CONFLICT(id) DO UPDATE SET payload = excluded.payload")
    defer { sqlite3_finalize(query) }
    let data = try JSONEncoder().encode(state)
    let result = data.withUnsafeBytes { bytes in
      guard sqlite3_bind_blob(query, 1, bytes.baseAddress, Int32(bytes.count), nil) == SQLITE_OK else {
        return SQLITE_ERROR
      }
      let result = sqlite3_step(query)
      sqlite3_reset(query)
      sqlite3_clear_bindings(query)
      return result
    }
    guard result == SQLITE_DONE else { throw CatSaveError.storage }
  }

  private func creditedTokens(id: String) throws -> Int64? {
    try withLedgerStatement(.readTokens) { read in
      try id.withCString { text in
        guard sqlite3_bind_text(read, 1, text, -1, nil) == SQLITE_OK else { throw CatSaveError.storage }
        switch sqlite3_step(read) {
        case SQLITE_ROW: return sqlite3_column_int64(read, 0)
        case SQLITE_DONE: return nil
        default: throw CatSaveError.storage
        }
      }
    }
  }

  func credit(id: String, total: Int64, startsAtObservation: Bool = false) throws -> Int64 {
    let previous = try creditedTokens(id: id)
    let oldTotal = previous ?? 0
    guard oldTotal >= 0 else { throw CatSaveError.invalidSave }
    let isBaseline = previous == nil && startsAtObservation
    guard total >= 0, total > oldTotal || isBaseline else { return 0 }
    let result = try withLedgerStatement(.writeTokens) { write in
      id.withCString { text in
        guard sqlite3_bind_text(write, 1, text, -1, nil) == SQLITE_OK,
          sqlite3_bind_int64(write, 2, total) == SQLITE_OK
        else { return SQLITE_ERROR }
        return sqlite3_step(write)
      }
    }
    guard result == SQLITE_DONE else { throw CatSaveError.storage }
    return isBaseline ? 0 : total - oldTotal
  }

  private func creditedCost(id: String) throws -> (amount: Double?, estimated: Bool)? {
    try withLedgerStatement(.readCost) { query in
      try id.withCString { text in
        guard sqlite3_bind_text(query, 1, text, -1, nil) == SQLITE_OK else { throw CatSaveError.storage }
        switch sqlite3_step(query) {
        case SQLITE_DONE: return nil
        case SQLITE_ROW:
          let amount = sqlite3_column_type(query, 0) == SQLITE_NULL ? nil : sqlite3_column_double(query, 0)
          return (amount, sqlite3_column_int(query, 1) == 1)
        default: throw CatSaveError.storage
        }
      }
    }
  }

  func isAlreadyCredited(id: String, sample: CatUsageSample, tracksCost: Bool) throws -> Bool {
    guard let tokens = try creditedTokens(id: id), tokens >= sample.tokens else { return false }
    guard tracksCost else { return true }
    guard let previous = try creditedCost(id: id) else { return false }
    return sample.ledgerCost == nil
      || (previous.amount == sample.ledgerCost && previous.estimated == sample.costEstimated)
  }

  func creditUsage(id: String, sample: CatUsageSample) throws -> (tokens: Int64, recorded: Double?, estimated: Double?)
  {
    let tokens = try credit(id: id, total: sample.tokens)
    let amount = sample.ledgerCost
    let previous = try creditedCost(id: id)
    if let previous, amount == nil || (previous.amount == amount && previous.estimated == sample.costEstimated) {
      return (tokens, nil, nil)
    }
    let result = try withLedgerStatement(.writeCost) { write in
      id.withCString { text in
        guard sqlite3_bind_text(write, 1, text, -1, nil) == SQLITE_OK,
          sqlite3_bind_int(write, 3, sample.costEstimated ? 1 : 0) == SQLITE_OK
        else { return SQLITE_ERROR }
        let bound = amount.map { sqlite3_bind_double(write, 2, $0) } ?? sqlite3_bind_null(write, 2)
        return bound == SQLITE_OK ? sqlite3_step(write) : bound
      }
    }
    guard result == SQLITE_DONE else { throw CatSaveError.storage }
    // Earlier saves retained daily sums but had no per-record cost. Preserve that
    // history and apply exact corrections starting with the first observation here.
    let oldAmount =
      previous != nil
      ? previous?.amount
      : amount.map { $0 * (1 - Double(tokens) / Double(sample.tokens)) }
    let oldEstimate = previous?.estimated ?? sample.costEstimated
    func delta(_ estimated: Bool) -> Double? {
      let current = estimated == sample.costEstimated ? amount : nil
      let old = estimated == oldEstimate ? oldAmount : nil
      guard current != nil || old != nil else { return nil }
      return (current ?? 0) - (old ?? 0)
    }
    return (tokens, delta(false), delta(true))
  }

  func export(to url: URL) throws {
    let temporary = url.deletingLastPathComponent().appending(path: ".usagebar-\(UUID().uuidString).sqlite")
    let files = FileManager.default
    defer { try? files.removeItem(at: temporary) }
    try writeCopy(to: temporary)
    if files.fileExists(atPath: url.path) {
      _ = try files.replaceItemAt(url, withItemAt: temporary)
    } else {
      try files.moveItem(at: temporary, to: url)
    }
  }

  private func writeCopy(to url: URL) throws {
    var output: OpaquePointer?
    defer { sqlite3_close(output) }
    guard sqlite3_open_v2(url.path, &output, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
      let backup = sqlite3_backup_init(output, "main", handle, "main")
    else { throw CatSaveError.storage }
    let result = sqlite3_backup_step(backup, -1)
    let finish = sqlite3_backup_finish(backup)
    guard result == SQLITE_DONE, finish == SQLITE_OK else { throw CatSaveError.storage }
  }

  private func execute(_ sql: String) throws {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw CatSaveError.storage }
  }

  private func statement(_ sql: String) throws -> OpaquePointer {
    var result: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &result, nil) == SQLITE_OK, let result else {
      throw CatSaveError.storage
    }
    return result
  }

  private func withLedgerStatement<Result>(_ query: LedgerQuery, run: (OpaquePointer) throws -> Result) throws -> Result
  {
    let prepared = try ledgerStatements[query] ?? statement(query.rawValue)
    ledgerStatements[query] = prepared
    defer {
      sqlite3_reset(prepared)
      sqlite3_clear_bindings(prepared)
    }
    return try run(prepared)
  }
}

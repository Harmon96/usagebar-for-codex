import Combine
import CryptoKit
import Foundation

enum CatPhase: String, Codable, Sendable {
  case box, kitten, adult
}

enum CatDisplay: String, CaseIterable, Codable, Identifiable {
  case original, catAndPercentage, catOnly
  var id: Self { self }
}

struct CatPet: Identifiable, Codable, Sendable {
  let id: UUID
  let kindID: String
  let coat: Int
  let shiny: Bool
  var name: String
  let personality: String
  let discoveredAt: Date
  var settledAt: Date?
  var reachedAdult: Bool?

  var isAdult: Bool { reachedAdult == true || settledAt != nil }
}

struct CatUsageDay: Identifiable, Codable, Sendable {
  let date: Date
  let provider: CatProvider
  var tokens: Int64
  var estimatedTokens: Int64
  var recordedCostUSD: Double?
  var estimatedCostUSD: Double?

  var costUSD: Double? {
    guard recordedCostUSD != nil || estimatedCostUSD != nil else { return nil }
    return (recordedCostUSD ?? 0) + (estimatedCostUSD ?? 0)
  }

  var costEstimated: Bool { estimatedCostUSD != nil }

  var id: String { provider.rawValue + ":" + String(date.timeIntervalSince1970) }
}

private let personalities = ["호기심 많음", "장난꾸러기", "느긋함", "수줍음", "새침함", "사교적"]

struct CatCollectionState: Codable {
  var version = 2
  var enabled = false
  var phase = CatPhase.box
  var progress: Int64 = 0
  var activeID: UUID?
  var pinnedID: UUID?
  var pets: [CatPet] = []
  var providers: Set<CatProvider> = [.codex]
  var roots: [String: [String]] = [:]
  var providerStart: [String: Date] = [:]
  var statuses: [String: String] = [:]
  var daily: [CatUsageDay] = []
  var difficulty = 100
  var display = CatDisplay.catAndPercentage
  var startedAt: Date?
  var lastScan: Date?

  var active: CatPet? { pets.first { $0.id == activeID } }

  mutating func enable(at date: Date, includeClaude: Bool) {
    enabled = true
    if startedAt == nil {
      startedAt = date
      if includeClaude { providers.insert(.claude) }
    }
    for provider in providers {
      providerStart[provider.rawValue] = date
    }
  }

  var target: Int64 {
    let base: Int64
    switch phase {
    case .box: base = 500_000
    case .kitten: base = 2_000_000
    case .adult: base = 5_000_000
    }
    return base * Int64(difficulty) / 100
  }

  mutating func grow<R: RandomNumberGenerator>(
    _ tokens: Int64, at now: Date, using random: inout R
  ) {
    var unspent = tokens
    while unspent > 0 {
      let consumed = min(unspent, target - progress)
      progress += consumed
      unspent -= consumed
      guard progress == target else { break }
      progress = 0
      switch phase {
      case .box:
        meet(at: now, using: &random)
      case .kitten:
        if let index = pets.firstIndex(where: { $0.id == activeID }) {
          pets[index].reachedAdult = true
        }
        phase = .adult
      case .adult:
        if let index = pets.firstIndex(where: { $0.id == activeID }) {
          pets[index].settledAt = now
        }
        activeID = nil
        phase = .box
      }
    }
  }

  private mutating func meet<R: RandomNumberGenerator>(at now: Date, using random: inout R) {
    let pools = CatCatalog.encounterPools
    let weightSum = pools.reduce(0) { $0 + $1.weight }
    guard weightSum > 0 else { return }
    var roll = Int.random(in: 0..<weightSum, using: &random)
    var kinds: [CatKind] = []
    for pool in pools {
      if roll < pool.weight {
        kinds = pool.kinds
        break
      }
      roll -= pool.weight
    }
    let seen = Set(pets.map(\.kindID))
    let unseen = kinds.filter { !seen.contains($0.id) }
    guard let kind = (unseen.isEmpty ? kinds : unseen).randomElement(using: &random) else { return }
    let pet = CatPet(
      id: UUID(), kindID: kind.id, coat: Int.random(in: kind.coats.indices, using: &random),
      shiny: Int.random(in: 0..<100, using: &random) == 0,
      name: kind.name, personality: personalities.randomElement(using: &random) ?? personalities[0],
      discoveredAt: now, settledAt: nil
    )
    pets.append(pet)
    activeID = pet.id
    phase = .kitten
  }

  func validate() throws {
    guard (1...2).contains(version), [50, 100, 200].contains(difficulty), (0..<target).contains(progress),
      Set(pets.map(\.id)).count == pets.count, Set(daily.map(\.id)).count == daily.count,
      !enabled || (startedAt != nil && providers.allSatisfy({ providerStart[$0.rawValue] != nil })),
      pinnedID == nil || pets.contains(where: { $0.id == pinnedID }),
      daily.allSatisfy({ $0.tokens >= 0 && (0...$0.tokens).contains($0.estimatedTokens) }),
      (phase == .box && activeID == nil) || (phase != .box && active != nil),
      pets.allSatisfy({ pet in CatCatalog.kind(pet.kindID)?.coats.indices.contains(pet.coat) == true })
    else { throw CatSaveError.invalidSave }
  }
}

struct CatPreparedScan: Sendable {
  typealias Observations = [CatProvider: [String: CatUsageSample]]

  struct Change: Sendable {
    let sample: CatUsageSample
    let digest: String

    func ledgerKey(for provider: CatProvider, since start: Date) -> (id: String, tracksCost: Bool)? {
      if provider == .hermes && sample.date < start {
        // The initial observation may include usage from before this opt-in.
        return ("hermes-since:\(start.timeIntervalSinceReferenceDate):\(digest)", false)
      }
      guard sample.date >= start, sample.tokens > 0 else { return nil }
      return (provider.rawValue + ":" + digest, true)
    }
  }

  let observations: Observations
  private(set) var changes: [CatProvider: [Change]]

  init(batches: [CatProvider: CatUsageBatch], now: Date, previous: Observations, ledger: URL? = nil) {
    var observations: Observations = [:]
    var changes: [CatProvider: [Change]] = [:]
    for (provider, batch) in batches {
      let known = previous[provider] ?? [:]
      var seen = [String: CatUsageSample](minimumCapacity: batch.samples.count)
      var changed: [Change] = []
      for sample in batch.samples {
        if Task.isCancelled { break }
        guard sample.date <= now, !sample.id.isEmpty, (0...100_000_000_000).contains(sample.tokens) else { continue }
        let last = seen.updateValue(sample, forKey: sample.id) ?? known[sample.id]
        if last != sample {
          let digest = SHA256.hash(data: Data(sample.id.utf8)).description
          changed.append(Change(sample: sample, digest: digest))
        }
      }
      observations[provider] = seen
      changes[provider] = changed
    }
    self.observations = observations
    self.changes = changes
    // A restart loses the observations but the existing token/cost ledger can still reject replay off the main actor.
    if previous.isEmpty, let ledger, changes.values.reduce(0, { $0 + $1.count }) >= 1_000, !Task.isCancelled,
      let uncredited = try? excludingCreditedChanges(in: ledger, now: now)
    {
      self.changes = uncredited
    }
  }

  private func excludingCreditedChanges(in location: URL, now: Date) throws -> [CatProvider: [Change]] {
    let disk = try CatDatabase(url: location, create: false, readOnly: true)
    guard try disk.hasCredits(), let state = try disk.currentState(), state.enabled else { return changes }
    var pending: [CatProvider: [Change]] = [:]
    for (provider, records) in changes {
      guard state.providers.contains(provider), let started = state.providerStart[provider.rawValue], started <= now
      else { continue }
      var seen: Set<String> = []
      var recurring: Set<String> = []
      for change in records where !seen.insert(change.digest).inserted { recurring.insert(change.digest) }
      pending[provider] = try records.filter { change in
        try Task.checkCancellation()
        guard let key = change.ledgerKey(for: provider, since: started) else { return false }
        // Let the writer replay multiple observations of the same record in their original order.
        if recurring.contains(change.digest) { return true }
        return try !disk.isAlreadyCredited(id: key.id, sample: change.sample, tracksCost: key.tracksCost)
      }
    }
    return pending
  }
}

private struct CatScanSelection: Equatable {
  let enabled: Bool
  let starts: [String: Date]
  let roots: [String: [String]]
  let providers: Set<CatProvider>

  init(_ state: CatCollectionState) {
    enabled = state.enabled
    starts = state.providerStart
    roots = state.roots
    providers = state.providers
  }
}

private enum CatScanInterruption: Error { case selectionChanged }

@MainActor
final class CatCollectionStore: ObservableObject {
  typealias UsageLoader = @Sendable (CatProvider, [URL], Date, Date) async -> CatUsageBatch

  @Published private(set) var state = CatCollectionState()
  @Published private(set) var scanning = false
  @Published private(set) var error: String?

  private let directory: URL
  private let legacyDirectory: URL?
  private let loadUsage: UsageLoader
  private var database: CatDatabase?
  private var scanTask: Task<Void, Never>?
  private var generation = 0
  private var scanApplication = 0
  private var fileRevision = 0
  private var lastAttempt: Date?
  private var appliedScan: (dataVersion: Int64, observations: CatPreparedScan.Observations)?

  var enabled: Bool { state.enabled }

  var displayedCat: CatPet? {
    if let pinned = state.pets.first(where: { $0.id == state.pinnedID }) { return pinned }
    return state.active
  }

  var desktopCat: CatPet? { displayedCat ?? state.pets.last }

  var displayedCatIsAdult: Bool {
    guard let cat = displayedCat else { return false }
    return cat.isAdult || (cat.id == state.activeID && state.phase == .adult)
  }

  convenience init() {
    let legacy = URL.applicationSupportDirectory.appending(
      path: "app.usagebar.menubar/cats", directoryHint: .isDirectory)
    self.init(directory: legacy.appending(path: "v2", directoryHint: .isDirectory), legacyDirectory: legacy)
  }

  init(
    directory: URL, legacyDirectory: URL? = nil,
    loadUsage: @escaping UsageLoader = CatCollectionStore.loadUsage
  ) {
    self.directory = directory
    self.legacyDirectory = legacyDirectory
    self.loadUsage = loadUsage
    let active = directory.appending(path: "collection.sqlite")
    do {
      try migrateLegacyCollectionIfNeeded()
      guard FileManager.default.fileExists(atPath: active.path) else {
        _ = try recoverNewestBackup()
        return
      }
      let stored = try? CatDatabase(url: active, create: false, readOnly: true)
      if let existing = try? stored?.load() {
        let disk = try CatDatabase(url: active, create: false)
        state = try disk.upgradeLegacyStateIfNeeded(existing)
        database = disk
      } else {
        if try recoverNewestBackup() { return }
        guard let stored, try stored.isEmptyBootstrap() else { throw CatSaveError.invalidSave }
        database = try CatDatabase(url: active, create: true)
      }
    } catch {
      self.error = error.localizedDescription
    }
  }

  func startOnFirstLaunch(at date: Date = .now) {
    guard state.startedAt == nil, error == nil else { return }
    update { draft in
      guard draft.startedAt == nil else { return }
      draft.enable(at: date, includeClaude: UserDefaults.standard.bool(forKey: claudeUsageEnabledPreferenceKey))
    }
  }

  func setEnabled(_ value: Bool) {
    guard state.enabled != value else { return }
    if update({ draft in
      guard draft.enabled != value else { return }
      if value {
        draft.enable(at: .now, includeClaude: UserDefaults.standard.bool(forKey: claudeUsageEnabledPreferenceKey))
      } else {
        draft.enabled = false
      }
    }) {
      resetScan()
      if value { refresh(force: true) }
    }
  }

  func setProvider(_ provider: CatProvider, _ enabled: Bool) {
    guard state.providers.contains(provider) != enabled else { return }
    if update({ draft in
      if enabled {
        draft.providers.insert(provider)
        draft.providerStart[provider.rawValue] = Date()
      } else {
        draft.providers.remove(provider)
        draft.statuses.removeValue(forKey: provider.rawValue)
      }
    }) {
      resetScan()
      refresh(force: true)
    }
  }

  func addRoot(_ url: URL, for provider: CatProvider) {
    let path = url.standardizedFileURL.path
    if update({ draft in
      if !draft.roots[provider.rawValue, default: []].contains(path) {
        draft.roots[provider.rawValue, default: []].append(path)
      }
    }) {
      resetScan()
      refresh(force: true)
    }
  }

  func removeRoot(_ path: String, for provider: CatProvider) {
    if update({ $0.roots[provider.rawValue]?.removeAll { $0 == path } }) {
      resetScan()
      refresh(force: true)
    }
  }

  func pin(_ id: UUID?) {
    update { draft in
      guard id == nil || draft.pets.contains(where: { $0.id == id }) else { return }
      draft.pinnedID = id
    }
  }

  func rename(_ id: UUID, to name: String) {
    let text = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(28))
    guard !text.isEmpty else { return }
    update { draft in
      guard let index = draft.pets.firstIndex(where: { $0.id == id }) else { return }
      draft.pets[index].name = text
    }
  }

  func setDisplay(_ value: CatDisplay) { update { $0.display = value } }

  func setDifficulty(_ value: Int) {
    guard [50, 100, 200].contains(value), value != state.difficulty else { return }
    update {
      let previousTarget = $0.target
      $0.difficulty = value
      $0.progress = $0.progress * $0.target / previousTarget
    }
  }

  func refresh(force: Bool = false) {
    guard !scanning else { return }
    do {
      if database != nil { _ = try prepareDatabase() }
    } catch {
      self.error = error.localizedDescription
      return
    }
    guard enabled, state.startedAt != nil else { return }
    let now = Date()
    guard force || lastAttempt.map({ now.timeIntervalSince($0) >= 300 }) ?? true else { return }
    lastAttempt = now
    let selection = CatScanSelection(state)
    let revision = generation
    let initialFileRevision = fileRevision
    let loadUsage = loadUsage
    scanning = true
    scanTask = Task { [weak self] in
      let batches = await withTaskGroup(of: (CatProvider, CatUsageBatch).self) { group in
        for provider in selection.providers {
          guard let since = selection.starts[provider.rawValue] else { continue }
          let extra = (selection.roots[provider.rawValue] ?? []).map { URL(fileURLWithPath: $0) }
          group.addTask { (provider, await loadUsage(provider, extra, since, now)) }
        }
        var results: [CatProvider: CatUsageBatch] = [:]
        for await (provider, batch) in group { results[provider] = batch }
        return results
      }
      guard let self, !Task.isCancelled, self.generation == revision else { return }
      if self.fileRevision != initialFileRevision {
        self.restartScan()
        return
      }
      await self.apply(batches, now: now, selection: selection)
      guard !Task.isCancelled, self.generation == revision else { return }
      self.scanning = false
      self.scanTask = nil
    }
  }

  nonisolated private static func loadUsage(
    _ provider: CatProvider, _ extra: [URL], _ since: Date, _ now: Date
  ) async -> CatUsageBatch {
    if provider == .codex {
      return await UsageAnalyticsLoader.loadForCats(extra: extra, since: since, now: now)
    }
    return await CatUsageProviders.scan(
      provider, roots: CatUsageProviders.defaultRoots(provider), customRoots: extra, since: since, now: now)
  }

  private func resetScan() {
    generation += 1
    scanning = false
    scanTask?.cancel()
    scanTask = nil
    lastAttempt = nil
    appliedScan = nil
  }

  private func restartScan() {
    resetScan()
    refresh(force: true)
  }

  func apply(_ batches: [CatProvider: CatUsageBatch], now: Date) async {
    await apply(batches, now: now, selection: nil)
  }

  private func apply(
    _ batches: [CatProvider: CatUsageBatch], now: Date, selection: CatScanSelection?
  ) async {
    guard state.enabled || database != nil else { return }
    let scanGeneration = generation
    let initialFileRevision = fileRevision
    scanApplication += 1
    let application = scanApplication
    let isCurrent = { !Task.isCancelled && self.generation == scanGeneration && self.scanApplication == application }
    let ledger = directory.appending(path: "collection.sqlite")
    do {
      while isCurrent() {
        let disk = try prepareDatabase()
        if fileRevision != initialFileRevision && scanning {
          // A restore may have changed the providers or roots behind this scan.
          restartScan()
          return
        }
        guard state.enabled else { return }
        let dataVersion: Int64
        do {
          dataVersion = try disk.dataVersion()
        } catch {
          if try disk.fileWasReplaced() { continue }
          throw error
        }
        let previous = appliedScan.flatMap { $0.dataVersion == dataVersion ? $0.observations : nil } ?? [:]
        let task = Task.detached(priority: .utility) {
          CatPreparedScan(batches: batches, now: now, previous: previous, ledger: ledger)
        }
        let prepared = await withTaskCancellationHandler {
          await task.value
        } onCancel: {
          task.cancel()
        }
        guard isCurrent() else { return }
        // A partial scan can commit changes before cancellation. Only a completed scan can be reused.
        appliedScan = nil
        // If a different connection wrote or replaced the file during preparation, try again.
        guard
          try await commitScan(
            prepared, batches: batches, now: now, selection: selection, on: disk, dataVersion: dataVersion,
            isCurrent: isCurrent)
        else { continue }
        guard isCurrent() else { return }
        appliedScan = (dataVersion, prepared.observations)
        autoBackupIfNeeded(at: now)
        return
      }
    } catch CatScanInterruption.selectionChanged {
      guard isCurrent() else { return }
      do {
        guard let latest = try prepareDatabase().currentState() else { throw CatSaveError.invalidSave }
        state = latest
        restartScan()
      } catch {
        self.error = error.localizedDescription
      }
    } catch {
      if isCurrent() { self.error = error.localizedDescription }
    }
  }

  private func commitScan(
    _ prepared: CatPreparedScan, batches: [CatProvider: CatUsageBatch], now: Date,
    selection: CatScanSelection?, on disk: CatDatabase, dataVersion: Int64, isCurrent: () -> Bool
  ) async throws -> Bool {
    let chunkSize = 1_000
    func commitChanges(
      _ changes: [CatProvider: ArraySlice<CatPreparedScan.Change>], finishing: Bool
    ) throws -> Bool {
      guard isCurrent() else { return false }
      return try commit(on: disk, expecting: dataVersion) { draft in
        if let selection, CatScanSelection(draft) != selection { throw CatScanInterruption.selectionChanged }
        try Self.apply(changes, completing: finishing ? batches : nil, now: now, to: &draft, on: disk)
      }
    }

    if prepared.changes.values.reduce(0, { $0 + $1.count }) <= chunkSize {
      return try commitChanges(prepared.changes.mapValues { $0[...] }, finishing: true)
    }

    // Each write keeps growth and its ledger in one transaction. Leave the scan pending between writes
    // so the main run loop can handle input and a stopped scan can resume from durable credits.
    for provider in CatProvider.allCases {
      guard let records = prepared.changes[provider] else { continue }
      for start in stride(from: 0, to: records.count, by: chunkSize) {
        let end = min(start + chunkSize, records.count)
        guard try commitChanges([provider: records[start..<end]], finishing: false) else { return false }
        try? await Task.sleep(for: .milliseconds(1))
      }
    }
    return try commitChanges([:], finishing: true)
  }

  private static func apply(
    _ changes: [CatProvider: ArraySlice<CatPreparedScan.Change>], completing batches: [CatProvider: CatUsageBatch]?,
    now: Date,
    to draft: inout CatCollectionState, on disk: CatDatabase
  ) throws {
    guard draft.enabled else { return }
    let calendar = Calendar.current
    let cutoff = calendar.date(from: DateComponents(year: calendar.component(.year, from: now) - 1)) ?? .distantPast
    var daily = Dictionary(uniqueKeysWithValues: draft.daily.filter { $0.date >= cutoff }.map { ($0.id, $0) })
    var growth: Int64 = 0
    for provider in CatProvider.allCases {
      guard draft.providers.contains(provider), let started = draft.providerStart[provider.rawValue], started <= now
      else { continue }
      if let batch = batches?[provider] {
        draft.statuses[provider.rawValue] = batch.status
      }
      for change in changes[provider] ?? [] {
        let sample = change.sample
        guard let key = change.ledgerKey(for: provider, since: started) else { continue }
        let credit: (tokens: Int64, recorded: Double?, estimated: Double?)
        if key.tracksCost {
          credit = try disk.creditUsage(id: key.id, sample: sample)
        } else {
          credit = (try disk.credit(id: key.id, total: sample.tokens, startsAtObservation: true), nil, nil)
        }
        guard credit.tokens > 0 || credit.recorded != nil || credit.estimated != nil else { continue }
        growth += credit.tokens
        let day = calendar.startOfDay(for: key.tracksCost ? sample.date : now)
        guard day >= cutoff else { continue }
        let entry = CatUsageDay(date: day, provider: provider, tokens: 0, estimatedTokens: 0)
        var totals = daily[entry.id] ?? entry
        totals.tokens += credit.tokens
        if sample.estimated { totals.estimatedTokens += credit.tokens }
        if let recorded = credit.recorded {
          totals.recordedCostUSD = max(0, (totals.recordedCostUSD ?? 0) + recorded)
        }
        if let estimated = credit.estimated {
          totals.estimatedCostUSD = max(0, (totals.estimatedCostUSD ?? 0) + estimated)
        }
        daily[entry.id] = totals
      }
    }
    draft.daily = daily.values.sorted {
      $0.date == $1.date ? $0.provider.rawValue < $1.provider.rawValue : $0.date < $1.date
    }
    var random = SystemRandomNumberGenerator()
    draft.grow(growth, at: now, using: &random)
    if batches != nil { draft.lastScan = now }
  }

  @discardableResult
  private func update(_ change: (inout CatCollectionState) throws -> Void) -> Bool {
    do {
      for _ in 0..<2 {
        let disk = try prepareDatabase()
        if try commit(on: disk, change) { return true }
      }
      throw CatSaveError.storage
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  private func commit(
    on disk: CatDatabase, expecting dataVersion: Int64? = nil, _ change: (inout CatCollectionState) throws -> Void
  ) throws -> Bool {
    var committed: CatCollectionState?
    do {
      try disk.transaction {
        guard try !disk.fileWasReplaced() else { return }
        if let dataVersion, try disk.dataVersion() != dataVersion { return }
        var draft = try disk.currentState() ?? state
        try change(&draft)
        try draft.validate()
        try disk.save(draft)
        committed = draft
      }
    } catch {
      if try disk.fileWasReplaced() { return false }
      throw error
    }
    guard let committed else { return false }
    state = committed
    error = nil
    return true
  }

  private func prepareDatabase() throws -> CatDatabase {
    let location = directory.appending(path: "collection.sqlite")
    if let database {
      guard try database.fileWasReplaced() else { return database }
      let current = try CatDatabase(url: location, create: false, readOnly: true).load()
      let reopened = try CatDatabase(url: location, create: false)
      self.database = reopened
      fileRevision += 1
      lastAttempt = nil
      appliedScan = nil
      state = try reopened.upgradeLegacyStateIfNeeded(current)
      error = nil
      return reopened
    }
    try migrateLegacyCollectionIfNeeded()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    if FileManager.default.fileExists(atPath: location.path) {
      let stored = try CatDatabase(url: location, create: false, readOnly: true)
      if let existing = try? stored.load() {
        let disk = try CatDatabase(url: location, create: false)
        state = try disk.upgradeLegacyStateIfNeeded(existing)
        database = disk
        return disk
      }
      guard try stored.isEmptyBootstrap() else { throw CatSaveError.invalidSave }
    } else {
      guard try Self.backupFiles(in: backupDirectory).isEmpty else { throw CatSaveError.invalidSave }
    }
    let disk = try CatDatabase(url: location, create: true)
    database = disk
    return disk
  }

  private var backupDirectory: URL { directory.appending(path: "Backups", directoryHint: .isDirectory) }

  private func autoBackupIfNeeded(at date: Date) {
    let stamp = date.formatted(.iso8601.year().month().day())
    let destination = backupDirectory.appending(path: "daily-\(stamp).sqlite")
    guard !FileManager.default.fileExists(atPath: destination.path) else { return }
    saveBackup(to: destination)
    let backups = (try? Self.backupFiles(in: backupDirectory).filter { $0.lastPathComponent.hasPrefix("daily-") }) ?? []
    for old in backups.dropFirst(7) { try? FileManager.default.removeItem(at: old) }
  }

  func backup() {
    saveBackup(to: backupDirectory.appending(path: "manual-\(UUID().uuidString).sqlite"))
  }

  func export(to url: URL) {
    guard url.standardizedFileURL != directory.appending(path: "collection.sqlite").standardizedFileURL else { return }
    saveBackup(to: url)
  }

  private func saveBackup(to url: URL) {
    do {
      guard database != nil else { return }
      let current = try prepareDatabase()
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try current.export(to: url)
    } catch {
      self.error = error.localizedDescription
    }
  }

  func restore(from url: URL) {
    do {
      guard url.standardizedFileURL != directory.appending(path: "collection.sqlite").standardizedFileURL else {
        return
      }
      try installBackup(from: url)
      resetScan()
      refresh(force: true)
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func installBackup(from url: URL) throws {
    let destination = directory.appending(path: "collection.sqlite")
    let files = FileManager.default
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let staged = directory.appending(path: ".restore-\(UUID().uuidString).sqlite")
    defer { try? files.removeItem(at: staged) }
    let restored = try Self.stageCollection(from: url, to: staged)
    if let database, files.fileExists(atPath: destination.path) {
      let active =
        try database.fileWasReplaced() ? CatDatabase(url: destination, create: false, readOnly: true) : database
      try files.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
      try active.export(to: backupDirectory.appending(path: "before-restore-\(UUID().uuidString).sqlite"))
    }
    try replaceSave(at: destination, with: staged)
    state = restored
    error = nil
  }

  private func replaceSave(at destination: URL, with staged: URL) throws {
    let files = FileManager.default
    var isDirectory: ObjCBool = false
    let replacing = files.fileExists(atPath: destination.path, isDirectory: &isDirectory)
    guard !isDirectory.boolValue else { throw CatSaveError.storage }
    let rollback = directory.appending(path: ".replaced-\(UUID().uuidString).sqlite")
    var installed = false
    do {
      if replacing {
        _ = try files.replaceItemAt(
          destination, withItemAt: staged, backupItemName: rollback.lastPathComponent,
          options: [.usingNewMetadataOnly, .withoutDeletingBackupItem])
      } else {
        try files.moveItem(at: staged, to: destination)
      }
      installed = true
      database = try CatDatabase(url: destination, create: false)
    } catch {
      if files.fileExists(atPath: rollback.path) {
        if files.fileExists(atPath: destination.path) {
          _ = try? files.replaceItemAt(destination, withItemAt: rollback, options: .usingNewMetadataOnly)
        } else {
          try? files.moveItem(at: rollback, to: destination)
        }
        // The connection held before replacement may refer to a different file after rollback.
        if database != nil { database = try? CatDatabase(url: destination, create: false) }
        resetScan()
      } else if installed && !replacing {
        try? files.removeItem(at: destination)
      }
      throw error
    }
    try? files.removeItem(at: rollback)
  }

  private static func stageCollection(from source: URL, to staged: URL) throws -> CatCollectionState {
    try CatDatabase(url: source, create: false, readOnly: true).export(to: staged)
    let snapshot = try CatDatabase(url: staged, create: false, readOnly: true).load()
    let disk = try CatDatabase(url: staged, create: false)
    return try disk.upgradeLegacyStateIfNeeded(snapshot)
  }

  private func migrateLegacyCollectionIfNeeded() throws {
    let files = FileManager.default
    guard let legacyDirectory, !files.fileExists(atPath: directory.path),
      let source = try Self.legacySave(in: legacyDirectory)
    else { return }

    // Publish the entire directory at once. Its presence marks the migration complete,
    // so a missing v2 database can only be recovered from its own backups.
    let parent = directory.deletingLastPathComponent()
    let staging = parent.appending(path: ".migration-\(UUID().uuidString)", directoryHint: .isDirectory)
    try files.createDirectory(at: staging, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: staging) }
    _ = try Self.stageCollection(from: source, to: staging.appending(path: "collection.sqlite"))
    do {
      try files.moveItem(at: staging, to: directory)
    } catch {
      // Another instance may have published its complete snapshot first.
      let winner = directory.appending(path: "collection.sqlite")
      guard (try? CatDatabase(url: winner, create: false, readOnly: true).load()) != nil else { throw error }
    }
  }

  private static func legacySave(in directory: URL) throws -> URL? {
    let active = directory.appending(path: "collection.sqlite")
    let hasActive = FileManager.default.fileExists(atPath: active.path)
    let disk = hasActive ? try? CatDatabase(url: active, create: false, readOnly: true) : nil
    if (try? disk?.load()) != nil { return active }

    let backups = try backupFiles(in: directory.appending(path: "Backups", directoryHint: .isDirectory))
    for file in backups where (try? CatDatabase(url: file, create: false, readOnly: true).load()) != nil {
      return file
    }
    guard backups.isEmpty else { throw CatSaveError.invalidSave }
    if hasActive {
      guard let disk, try disk.isEmptyBootstrap() else { throw CatSaveError.invalidSave }
    }
    return nil
  }

  private static func backupFiles(in directory: URL) throws -> [URL] {
    let files: [URL]
    do {
      files = try FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return []
    }
    return files.filter { $0.pathExtension == "sqlite" }.sorted {
      let first =
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      let second =
        (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      return first > second
    }
  }

  private func recoverNewestBackup() throws -> Bool {
    let backups = try Self.backupFiles(in: backupDirectory)
    guard !backups.isEmpty else { return false }
    for file in backups {
      do {
        try installBackup(from: file)
        return true
      } catch {
        continue
      }
    }
    throw CatSaveError.invalidSave
  }
}

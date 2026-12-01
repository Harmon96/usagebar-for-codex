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

enum CatItem: String, CaseIterable, Codable, Identifiable {
  case treat, toy, charm, normalBox, uncommonBox, rareBox

  var id: Self { self }

  var title: String {
    switch self {
    case .treat: "간식"
    case .toy: "장난감"
    case .charm: "반짝 부적"
    case .normalBox: "일반 상자"
    case .uncommonBox: "고급 상자"
    case .rareBox: "희귀 상자"
    }
  }

  func price(percent: Int) -> Int64 {
    let base: Int
    switch self {
    case .treat: base = 2
    case .toy: base = 5
    case .charm: base = 20
    case .normalBox: base = 5
    case .uncommonBox: base = 12
    case .rareBox: base = 25
    }
    return Int64(max(1, (base * percent + 99) / 100))
  }

  var boxGrade: CatRarity? {
    switch self {
    case .normalBox: .common
    case .uncommonBox: .uncommon
    case .rareBox: .rare
    default: nil
    }
  }
}

struct CatPet: Identifiable, Codable, Sendable {
  let id: UUID
  let kindID: String
  let coat: Int
  let shiny: Bool
  var name: String
  var personality: String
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
  var version = 1
  var enabled = false
  var phase = CatPhase.box
  var progress: Int64 = 0
  var activeID: UUID?
  var pinnedID: UUID?
  var pets: [CatPet] = []
  var coins: Int64 = 0
  var coinRemainder: Int64 = 0
  var inventory: [String: Int] = [:]
  var shinyCharm = false
  var providers: Set<CatProvider> = [.codex]
  var roots: [String: [String]] = [:]
  var providerStart: [String: Date] = [:]
  var statuses: [String: String] = [:]
  var daily: [CatUsageDay] = []
  var difficulty = 100
  var prices = 100
  var display = CatDisplay.catAndPercentage
  var nextBox = CatRarity.common
  var startedAt: Date?
  var lastScan: Date?

  var target: Int64 { target(for: phase) }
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

  func target(for phase: CatPhase) -> Int64 {
    let base: Int64
    switch phase {
    case .box: base = 500_000
    case .kitten: base = 2_000_000
    case .adult: base = 5_000_000
    }
    return base * Int64(difficulty) / 100
  }

  mutating func grow<R: RandomNumberGenerator>(
    _ tokens: Int64, at now: Date, carryAfterSettlement: Bool = true, using random: inout R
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
        if !carryAfterSettlement { return }
      }
    }
  }

  private mutating func meet<R: RandomNumberGenerator>(at now: Date, using random: inout R) {
    let eligible = zip(CatRarity.allCases, [55, 36, 8, 1]).filter { rarity, _ in
      rarity.rawValue >= nextBox.rawValue && CatCatalog.all.contains { $0.rarity == rarity }
    }
    let weightSum = eligible.reduce(0) { $0 + $1.1 }
    guard weightSum > 0 else { return }
    var roll = Int.random(in: 0..<weightSum, using: &random)
    var grade = nextBox
    for (rarity, weight) in eligible {
      grade = rarity
      if roll < weight { break }
      roll -= weight
    }
    let kinds = CatCatalog.all.filter { $0.rarity == grade }
    let seen = Set(pets.map(\.kindID))
    let unseen = kinds.filter { !seen.contains($0.id) }
    guard let kind = (unseen.isEmpty ? kinds : unseen).randomElement(using: &random) else { return }
    let pet = CatPet(
      id: UUID(), kindID: kind.id, coat: Int.random(in: kind.coats.indices, using: &random),
      shiny: Int.random(in: 0..<100, using: &random) < (shinyCharm ? 3 : 1),
      name: kind.name, personality: personalities.randomElement(using: &random) ?? personalities[0],
      discoveredAt: now, settledAt: nil
    )
    pets.append(pet)
    activeID = pet.id
    phase = .kitten
    nextBox = .common
  }

  func validate() throws {
    guard version == 1, [50, 100, 200].contains(difficulty), [50, 100, 200].contains(prices),
      coins >= 0, (0..<1_000_000).contains(coinRemainder),
      (0..<target).contains(progress),
      inventory.values.allSatisfy({ (0...1_000_000).contains($0) }),
      Set(pets.map(\.id)).count == pets.count, Set(daily.map(\.id)).count == daily.count,
      !enabled || (startedAt != nil && providers.allSatisfy({ providerStart[$0.rawValue] != nil })),
      pinnedID == nil || pets.contains(where: { $0.id == pinnedID }),
      daily.allSatisfy({ $0.tokens >= 0 && (0...$0.tokens).contains($0.estimatedTokens) }),
      (phase == .box && activeID == nil) || (phase != .box && active != nil),
      pets.allSatisfy({ pet in CatCatalog.kind(pet.kindID)?.coats.indices.contains(pet.coat) == true })
    else { throw CatSaveError.invalidSave }
  }

  private enum CodingKeys: String, CodingKey {
    case version, enabled, phase, progress, activeID, pinnedID, pets, coins, coinRemainder, inventory, shinyCharm
    case providers, roots, providerStart, statuses, daily, difficulty, prices, display, nextBox, startedAt, lastScan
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
  private let loadUsage: UsageLoader
  private var database: CatDatabase?
  private var scanTask: Task<Void, Never>?
  private var generation = 0
  private var scanApplication = 0
  private var fileRevision = 0
  private var lastAttempt: Date?
  private var pendingLimits: [(CatProvider, Int, Int64)] = []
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

  init(
    directory: URL = .applicationSupportDirectory.appending(
      path: "app.usagebar.menubar/cats", directoryHint: .isDirectory),
    loadUsage: @escaping UsageLoader = CatCollectionStore.loadUsage
  ) {
    self.directory = directory
    self.loadUsage = loadUsage
    let active = directory.appending(path: "collection.sqlite")
    do {
      guard FileManager.default.fileExists(atPath: active.path) else {
        _ = try recoverNewestBackup()
        return
      }
      let stored = try? CatDatabase(url: active, create: false, readOnly: true)
      let create: Bool
      if let existing = try? stored?.load() {
        state = existing
        create = false
      } else {
        if try recoverNewestBackup() { return }
        guard let stored, try stored.isEmptyBootstrap() else { throw CatSaveError.invalidSave }
        create = true
      }
      database = try CatDatabase(url: active, create: create)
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

  func setPrices(_ value: Int) {
    guard [50, 100, 200].contains(value) else { return }
    update { $0.prices = value }
  }

  func buy(_ item: CatItem, count: Int) {
    guard (1...99).contains(count) else { return }
    update { draft in
      let owned = draft.inventory[item.rawValue, default: 0]
      if item == .charm && (count != 1 || owned > 0 || draft.shinyCharm) { return }
      let cost = item.price(percent: draft.prices) * Int64(count)
      guard draft.coins >= cost, owned + count <= 1_000_000 else { return }
      draft.coins -= cost
      draft.inventory[item.rawValue] = owned + count
    }
  }

  func use(_ item: CatItem, count: Int) {
    guard count > 0, item == .treat || count == 1 else { return }
    update { draft in
      let owned = draft.inventory[item.rawValue, default: 0]
      guard owned >= count else { return }
      var spent = count
      if let grade = item.boxGrade {
        if draft.phase == .adult, let index = draft.pets.firstIndex(where: { $0.id == draft.activeID }) {
          draft.pets[index].reachedAdult = true
        }
        draft.phase = .box
        draft.progress = 0
        draft.activeID = nil
        draft.nextBox = grade
      } else {
        switch item {
        case .treat:
          guard draft.phase != .box else { return }
          let remaining = draft.target - draft.progress + (draft.phase == .kitten ? draft.target(for: .adult) : 0)
          spent = min(count, Int((remaining + 499_999) / 500_000))
          var random = SystemRandomNumberGenerator()
          draft.grow(Int64(spent) * 500_000, at: .now, carryAfterSettlement: false, using: &random)
        case .charm:
          guard !draft.shinyCharm else { return }
          draft.shinyCharm = true
        case .toy:
          guard let index = draft.pets.firstIndex(where: { $0.id == draft.activeID }),
            let trait = personalities.filter({ $0 != draft.pets[index].personality }).randomElement()
          else { return }
          draft.pets[index].personality = trait
        default: return
        }
      }
      draft.inventory[item.rawValue] = owned - spent
    }
  }

  func observeLimit(_ provider: CatProvider, minutes: Int, used: Double, resetsAt: Date, receivedAt: Date) {
    guard enabled, state.providers.contains(provider),
      let started = state.providerStart[provider.rawValue], receivedAt >= started,
      resetsAt > .now, used >= 100, minutes == 300 || minutes == 10080,
      let resetTimestamp = Int64(exactly: resetsAt.timeIntervalSince1970.rounded(.towardZero))
    else { return }
    pendingLimits.append((provider, minutes, resetTimestamp))
    applyLimits()
  }

  private func applyLimits() {
    guard !pendingLimits.isEmpty else { return }
    let limits = pendingLimits
    if updateLedger({ draft, disk in
      for (provider, minutes, resetTimestamp) in limits {
        let id = "limit:\(provider.rawValue):\(minutes):\(resetTimestamp)"
        if try disk.credit(id: id, total: 1) == 1 {
          draft.inventory[CatItem.treat.rawValue, default: 0] += minutes == 300 ? 1 : 3
        }
      }
    }) {
      pendingLimits.removeAll()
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
      self.applyLimits()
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
    pendingLimits.removeAll()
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
    let spend = draft.coinRemainder + growth
    draft.coins += spend / 1_000_000
    draft.coinRemainder = spend % 1_000_000
    var random = SystemRandomNumberGenerator()
    draft.grow(growth, at: now, using: &random)
    if batches != nil { draft.lastScan = now }
  }

  @discardableResult
  private func update(_ change: (inout CatCollectionState) throws -> Void) -> Bool {
    updateLedger { draft, _ in try change(&draft) }
  }

  @discardableResult
  private func updateLedger(_ change: (inout CatCollectionState, CatDatabase) throws -> Void) -> Bool {
    do {
      for _ in 0..<2 {
        let disk = try prepareDatabase()
        if try commit(on: disk, { draft in try change(&draft, disk) }) { return true }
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
      state = current
      error = nil
      return reopened
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let create: Bool
    if FileManager.default.fileExists(atPath: location.path) {
      let stored = try CatDatabase(url: location, create: false, readOnly: true)
      if (try? stored.load()) != nil {
        create = false
      } else {
        guard try stored.isEmptyBootstrap() else { throw CatSaveError.invalidSave }
        create = true
      }
    } else {
      guard try backupFiles().isEmpty else { throw CatSaveError.invalidSave }
      create = true
    }
    let disk = try CatDatabase(url: location, create: create)
    database = disk
    return disk
  }

  private var backupDirectory: URL { directory.appending(path: "Backups", directoryHint: .isDirectory) }

  private func autoBackupIfNeeded(at date: Date) {
    let stamp = date.formatted(.iso8601.year().month().day())
    let destination = backupDirectory.appending(path: "daily-\(stamp).sqlite")
    guard !FileManager.default.fileExists(atPath: destination.path) else { return }
    saveBackup(to: destination)
    let backups = (try? backupFiles().filter { $0.lastPathComponent.hasPrefix("daily-") }) ?? []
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
    let incoming = try CatDatabase(url: url, create: false, readOnly: true)
    try incoming.export(to: staged)
    let restored = try CatDatabase(url: staged, create: false, readOnly: true).load()
    // Give older saves the current ledger while the active file is still untouched.
    _ = try CatDatabase(url: staged, create: false)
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

  private func backupFiles() throws -> [URL] {
    let files: [URL]
    do {
      files = try FileManager.default.contentsOfDirectory(
        at: backupDirectory, includingPropertiesForKeys: [.contentModificationDateKey])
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
    let backups = try backupFiles()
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

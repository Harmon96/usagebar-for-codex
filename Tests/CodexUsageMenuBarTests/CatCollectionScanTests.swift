import Foundation
import Testing

@testable import CodexUsageMenuBar

struct CatCollectionScanTests {
  @Test func aLargeWarmScanPreparesOnlyNewAndChangedSamples() {
    let now = Date()
    let count = 50_000
    var samples = (0..<count).map { CatUsageSample(id: "turn-\($0)", date: now, tokens: 1) }
    func prepare(after previous: CatPreparedScan.Observations = [:]) -> CatPreparedScan {
      CatPreparedScan(batches: [.codex: .init(samples: samples, status: nil)], now: now, previous: previous)
    }
    let initial = prepare()
    #expect(initial.changes[.codex]?.count == count)
    let unchanged = prepare(after: initial.observations)
    #expect(unchanged.changes[.codex]?.isEmpty == true)

    samples[10] = .init(id: "turn-10", date: now, tokens: 1, costUSD: 0.01)
    samples.append(.init(id: "appended", date: now, tokens: 5))
    let changed = prepare(after: unchanged.observations)
    #expect(changed.changes[.codex]?.map(\.sample.id) == ["turn-10", "appended"])
  }

  @MainActor
  @Test func aWarmScanCountsFutureRecordsWhenTheyBecomeEligibleAndUpdatesStatus() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let later = now.addingTimeInterval(60)
    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    let samples: [CatUsageSample] = [
      .init(id: "first", date: now, tokens: 80),
      .init(id: "future", date: later, tokens: 10),
    ]
    await store.apply([.codex: .init(samples: samples, status: "waiting")], now: now)
    #expect(store.state.progress == 80)
    #expect(store.state.statuses[CatProvider.codex.rawValue] == "waiting")
    await store.apply([.codex: .init(samples: samples, status: nil)], now: later)
    #expect(store.state.progress == 90)
    #expect(store.state.lastScan == later)
    #expect(store.state.statuses[CatProvider.codex.rawValue] == nil)
    #expect(store.error == nil)
  }

  @MainActor
  @Test func aRestartPreparesOnlyUncreditedTokensAndCostCorrectionsFromPersistedHistory() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    func batch(_ samples: [CatUsageSample]) -> [CatProvider: CatUsageBatch] {
      [.codex: .init(samples: samples, status: nil)]
    }
    var samples = (0..<2_000).map { CatUsageSample(id: "turn-\($0)", date: now, tokens: 1) }
    await store.apply(batch(samples), now: now)
    samples[10] = .init(id: "turn-10", date: now, tokens: 1, costUSD: 0.01)
    samples.append(.init(id: "appended", date: now, tokens: 5))
    let ledger = folder.appending(path: "collection.sqlite")
    let restart = CatPreparedScan(batches: batch(samples), now: now, previous: [:], ledger: ledger)
    #expect(restart.changes[.codex]?.map(\.sample.id) == ["turn-10", "appended"])
    let reopened = CatCollectionStore(directory: folder)
    await reopened.apply(batch(samples), now: now)
    #expect(reopened.state.progress == 2_005)
    #expect(reopened.state.daily.first?.recordedCostUSD == 0.01)
  }

  @MainActor
  @Test func aLedgerWriteFromAnotherStoreInvalidatesPreviouslySeenSamples() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let first = CatCollectionStore(directory: folder)
    first.startOnFirstLaunch(at: now)
    func batch(cost: Double) -> [CatProvider: CatUsageBatch] {
      [.codex: .init(samples: [.init(id: "shared", date: now, tokens: 100, costUSD: cost)], status: nil)]
    }
    await first.apply(batch(cost: 0.1), now: now)
    let second = CatCollectionStore(directory: folder)
    await second.apply(batch(cost: 0.2), now: now)
    #expect(second.state.daily.first?.recordedCostUSD == 0.2)
    await first.apply(batch(cost: 0.1), now: now)
    #expect(first.state.daily.first?.recordedCostUSD == 0.1)
    #expect(first.state.progress == 100)
  }

  @MainActor
  @Test func repeatedObservationsKeepTheirCostCorrectionsInOrderAcrossChunksAndRelaunch() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    var samples: [CatUsageSample] = [.init(id: "shared", date: now, tokens: 1, costUSD: 0.1)]
    samples += (0..<1_000).map { .init(id: "turn-\($0)", date: now, tokens: 1) }
    samples.append(.init(id: "shared", date: now, tokens: 2, costUSD: 0.2, costEstimated: true))
    let batch: [CatProvider: CatUsageBatch] = [.codex: .init(samples: samples, status: nil)]
    await store.apply(batch, now: now)
    await store.apply(batch, now: now)
    let reopened = CatCollectionStore(directory: folder)
    await reopened.apply(batch, now: now)
    #expect(reopened.state.progress == 1_002)
    #expect(reopened.state.daily.first?.recordedCostUSD == 0)
    #expect(reopened.state.daily.first?.estimatedCostUSD == 0.2)
    #expect(reopened.error == nil)
  }

  @MainActor
  @Test func aRestoredLedgerCollectsRecordsItHasNotSeenDuringItsAutomaticRefresh() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = CatCollectionStore(directory: folder) { provider, _, _, _ in
      let samples: [CatUsageSample] = provider == .codex ? [.init(id: "turn", date: now, tokens: 90)] : []
      return .init(samples: samples, status: nil)
    }
    store.startOnFirstLaunch(at: now)
    let beforeAnyUsage = folder.appending(path: "saved.sqlite")
    store.export(to: beforeAnyUsage)

    store.refresh(force: true)
    try await awaitRefresh(in: store)
    #expect(store.state.progress == 90)
    store.restore(from: beforeAnyUsage)
    try await awaitRefresh(in: store)
    #expect(store.state.progress == 90)
    #expect(store.state.daily.first?.tokens == 90)
    #expect(store.error == nil)
  }

  @MainActor
  @Test func anOpenStoreReopensTheLedgerAfterAnotherStoreRestoresIt() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let first = CatCollectionStore(directory: folder)
    first.startOnFirstLaunch(at: now)
    let backup = folder.appending(path: "before-usage.sqlite")
    first.export(to: backup)
    let batch: [CatProvider: CatUsageBatch] = [
      .codex: .init(samples: [.init(id: "turn", date: now, tokens: 90)], status: nil)
    ]
    await first.apply(batch, now: now)
    #expect(first.state.progress == 90)

    let second = CatCollectionStore(directory: folder) { _, _, _, _ in .init(samples: [], status: nil) }
    second.restore(from: backup)
    try await awaitRefresh(in: second)
    #expect(second.error == nil)
    #expect(second.state.progress == 0)

    await first.apply(batch, now: now)
    #expect(first.error == nil)
    #expect(first.state.progress == 90)
    #expect(CatCollectionStore(directory: folder).state.progress == 90)
  }

  @MainActor
  @Test func anExternalRestoreRestartsAStagedScanWithTheRestoredRoots() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let newRoot = folder.appending(path: "restored-logs", directoryHint: .isDirectory)
    let first = CatCollectionStore(directory: folder) { provider, roots, _, _ in
      guard provider == .codex else { return .init(samples: [], status: nil) }
      if roots.contains(where: { $0.path == newRoot.path }) {
        return .init(samples: [.init(id: "from-restored-root", date: now, tokens: 90)], status: nil)
      }
      return .init(samples: (0..<50_000).map { .init(id: "old-root-\($0)", date: now, tokens: 1) }, status: nil)
    }
    first.startOnFirstLaunch(at: now)
    let backup = folder.appending(path: "with-root-change.sqlite")
    var restored = first.state
    restored.roots[CatProvider.codex.rawValue] = [newRoot.path]
    try CatDatabase(url: backup, create: true).save(restored)

    first.refresh(force: true)
    let deadline = ContinuousClock.now + .seconds(5)
    while first.state.progress == 0, first.scanning, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(1))
    }
    try #require(first.scanning)
    try #require(first.state.progress > 0)
    let second = CatCollectionStore(directory: folder) { _, _, _, _ in .init(samples: [], status: nil) }
    second.restore(from: backup)
    #expect(second.error == nil)
    try await awaitRefresh(in: first)
    try await awaitRefresh(in: second)
    #expect(first.error == nil)
    #expect(first.state.progress == 90)
    #expect(CatCollectionStore(directory: folder).state.progress == 90)
  }

  @MainActor
  @Test func removingARootInAnotherStoreStopsCreditFromThatRoot() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let root = folder.appending(path: "old-logs", directoryHint: .isDirectory)
    var seed = CatCollectionState()
    seed.enable(at: now, includeClaude: false)
    seed.roots[CatProvider.codex.rawValue] = [root.path]
    try CatDatabase(url: folder.appending(path: "collection.sqlite"), create: true).save(seed)
    let first = CatCollectionStore(directory: folder) { _, roots, _, _ in
      guard !roots.isEmpty else { return .init(samples: [], status: nil) }
      return .init(samples: (0..<50_000).map { .init(id: "from-old-root-\($0)", date: now, tokens: 1) }, status: nil)
    }
    first.refresh(force: true)
    let deadline = ContinuousClock.now + .seconds(5)
    while first.state.progress == 0, first.scanning, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(1))
    }
    try #require(first.scanning)
    let alreadyCredited = first.state.progress
    try #require(alreadyCredited > 0)
    let second = CatCollectionStore(directory: folder) { _, _, _, _ in .init(samples: [], status: nil) }
    second.removeRoot(root.path, for: .codex)
    try await awaitRefresh(in: first)
    try await awaitRefresh(in: second)
    #expect(first.error == nil)
    #expect(first.state.progress == alreadyCredited)
    #expect(first.state.roots[CatProvider.codex.rawValue]?.isEmpty == true)
    #expect(CatCollectionStore(directory: folder).state.progress == alreadyCredited)
  }

  @MainActor
  @Test func cancellingALargeScanKeepsOnlyCompletedWritesAndCanResumeWithoutDoubleCounting() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date()
    let store = CatCollectionStore(directory: folder)
    store.startOnFirstLaunch(at: now)
    let count = 20_000
    func batch(cost: Double, count: Int) -> [CatProvider: CatUsageBatch] {
      var records = [CatUsageSample(id: "turn-0", date: now, tokens: 1, costUSD: cost)]
      records += (1..<count).map { CatUsageSample(id: "turn-\($0)", date: now, tokens: 1) }
      return [.codex: .init(samples: records, status: nil)]
    }
    await store.apply(batch(cost: 0.1, count: 1), now: now)
    let later = now.addingTimeInterval(60)
    let task = Task { await store.apply(batch(cost: 0.2, count: count), now: later) }
    let deadline = ContinuousClock.now + .seconds(5)
    while store.state.progress == 1, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(1))
    }
    task.cancel()
    await task.value
    let partial = store.state.progress
    #expect(partial > 1 && partial < count)
    #expect(store.state.lastScan == now)
    #expect(store.state.daily.first?.recordedCostUSD == 0.2)
    let reopened = CatCollectionStore(directory: folder)
    #expect(reopened.state.progress == partial)

    await store.apply(batch(cost: 0.1, count: count), now: later)
    #expect(store.state.progress == count)
    #expect(store.state.lastScan == later)
    #expect(store.state.daily.first?.recordedCostUSD == 0.1)
    #expect(store.error == nil)
  }

  @MainActor
  private func awaitRefresh(in store: CatCollectionStore) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while store.scanning, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(!store.scanning)
  }
}

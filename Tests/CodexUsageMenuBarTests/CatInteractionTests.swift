import AppKit
import Testing

@testable import CodexUsageMenuBar

@MainActor
struct CatInteractionTests {
  @Test func clickingTheBoxOpensHomeAndClickingTheNamedKittenPetsIt() async throws {
    let fixture = try DesktopFixture()
    defer { fixture.cleanUp() }
    var openedHome = 0
    let desktop = fixture.controller { openedHome += 1 }
    desktop.petCat()
    #expect(openedHome == 1)
    #expect(desktop.sprite.pose == .idle)

    let now = Date()
    fixture.store.startOnFirstLaunch(at: now)
    let sample = CatUsageSample(id: "first-cat", date: now, tokens: 500_000)
    await fixture.store.apply([.codex: CatUsageBatch(samples: [sample], status: nil)], now: now)
    let kitten = try #require(desktop.displayedCat)
    fixture.store.rename(kitten.id, to: "모찌")
    #expect(desktop.displayedCat?.name == "모찌")
    #expect(!desktop.displayedCatIsAdult)

    desktop.petCat()
    #expect(desktop.sprite.pose == .petted)
    #expect(desktop.sprite.frame == 0)
    #expect(openedHome == 1)
  }

  @Test func desktopMenuChoicesSurviveRelaunchAndOnlyOfferSupportedSizes() throws {
    let fixture = try DesktopFixture()
    defer { fixture.cleanUp() }
    let desktop = fixture.controller()
    #expect(desktop.roaming)
    #expect(!desktop.lowPower)
    #expect(desktop.size == 96)

    for size: CGFloat in [128, 160, 96] {
      desktop.setSize(size)
      #expect(fixture.controller().size == size)
    }
    desktop.setSize(110)
    #expect(desktop.size == 96)
    desktop.setRoaming(false)
    desktop.setLowPower(true)
    let reopened = fixture.controller()
    #expect(!reopened.roaming)
    #expect(reopened.lowPower)
    #expect(reopened.size == 96)
  }

  @Test func waitingAgentKeepsItsCaptionUntilItReturnsToIdle() throws {
    let fixture = try DesktopFixture()
    defer { fixture.cleanUp() }
    let desktop = fixture.controller()
    desktop.handleActivity(
      URL(string: "harmon-usagebar://agent?state=waiting&label=Claude%20Code&message=Review%20PR")!)
    desktop.handleActivity(URL(string: "harmon-usagebar://agent?state=working&label=Codex")!)
    #expect(desktop.activityText == "Claude Code · 입력 기다리는 중\nReview PR")

    for invalid in [
      "https://agent?state=idle&label=Claude%20Code",
      "harmon-usagebar://other?state=idle&label=Claude%20Code",
      "harmon-usagebar://agent?state=unknown&label=Claude%20Code",
    ] {
      desktop.handleActivity(URL(string: invalid)!)
      #expect(desktop.activityText == "Claude Code · 입력 기다리는 중\nReview PR")
    }
    desktop.handleActivity(URL(string: "harmon-usagebar://agent?state=idle&label=Claude%20Code")!)
    #expect(desktop.activityText == "Codex · 작업 중")
    desktop.handleActivity(URL(string: "harmon-usagebar://agent?state=idle&label=Codex")!)
    #expect(desktop.activityText == nil)
  }

  @Test func carryingKeepsTheFaceToTheLeftRegardlessOfTravelDirection() {
    #expect(!CatDesktopSprite(pose: .carried, facingRight: true).mirrorsArtwork)
    #expect(!CatDesktopSprite(pose: .carried, facingRight: false).mirrorsArtwork)
    #expect(CatDesktopSprite(pose: .walking, facingRight: true).mirrorsArtwork)
    #expect(!CatDesktopSprite(pose: .walking, facingRight: false).mirrorsArtwork)
  }

  private struct DesktopFixture {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let suiteName = UUID().uuidString
    let preferences: UserDefaults
    let store: CatCollectionStore

    @MainActor
    init() throws {
      preferences = try #require(UserDefaults(suiteName: suiteName))
      store = CatCollectionStore(directory: directory)
    }

    @MainActor
    func controller(onOpen: @escaping () -> Void = {}) -> CatDesktopController {
      CatDesktopController(store: store, preferences: preferences, onOpen: onOpen)
    }

    func cleanUp() {
      preferences.removePersistentDomain(forName: suiteName)
      try? FileManager.default.removeItem(at: directory)
    }
  }
}

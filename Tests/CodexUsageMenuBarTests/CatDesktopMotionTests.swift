import Foundation
import Testing

@testable import CodexUsageMenuBar

struct CatDesktopMotionTests {
  @Test func wandersThroughAllActivitiesAndChasesAnIndependentlyMovingButterfly() {
    var motion = CatDesktopMotion()
    var random = SeededRandom()
    let bounds = CGRect(x: -1440, y: 36, width: 1240, height: 700)
    let start = CGPoint(x: -900, y: 325)
    var origin = start
    var visited: [CatDesktopPose] = []
    var firstButterfly: CGPoint?
    var butterflyFlew = false
    var movedSafely = true
    var butterflyStayedInBounds = true
    var threwBall = false

    for _ in 0..<1000 {
      let frame = motion.advance(by: 0.04, from: origin, within: bounds, using: &random)
      if !visited.contains(frame.pose) { visited.append(frame.pose) }
      threwBall = threwBall || frame.ball != nil
      let delta = hypot(frame.origin.x - origin.x, frame.origin.y - origin.y)
      movedSafely = movedSafely && delta <= 155 * 0.04 + 0.001 && Self.contains(frame.origin, in: bounds)
      origin = frame.origin
      if let butterfly = frame.butterfly {
        butterflyStayedInBounds = butterflyStayedInBounds && Self.contains(butterfly, in: bounds)
        if let firstButterfly {
          butterflyFlew = butterflyFlew || hypot(butterfly.x - firstButterfly.x, butterfly.y - firstButterfly.y) > 35
        } else {
          firstButterfly = butterfly
        }
      }
    }

    #expect(visited == [.idle, .walking, .grooming, .rolling, .chasing])
    #expect(movedSafely)
    #expect(butterflyStayedInBounds)
    #expect(butterflyFlew)
    #expect(!threwBall)
    #expect(origin != start)
  }

  @Test func resettingAChaseClearsTheButterflyAndPausesAtTheNewOrigin() throws {
    var motion = CatDesktopMotion()
    var random = SeededRandom()
    var origin = CGPoint(x: 300, y: 300)
    let bounds = CGRect(x: 0, y: 0, width: 1500, height: 850)
    var sawChase = false
    for _ in 0..<400 {
      let frame = motion.advance(by: 0.1, from: origin, within: bounds, using: &random)
      origin = frame.origin
      if frame.butterfly != nil {
        sawChase = true
        break
      }
    }
    try #require(sawChase)
    motion.reset(delay: 1)
    let dragged = CGPoint(x: 450, y: 400)
    let reset = motion.advance(by: 0.2, from: dragged, within: bounds, using: &random)
    #expect(reset.origin == dragged)
    #expect(reset.pose == .idle)
    #expect(reset.butterfly == nil)
  }

  @Test func clampingHandlesSmallDisplaysAndCapsMovementAfterTimerSuspension() {
    var motion = CatDesktopMotion()
    motion.reset(delay: 0)
    var random = SeededRandom()
    let bounds = CGRect(x: 100, y: 40, width: 0, height: 0)
    let narrow = motion.advance(by: 30, from: .zero, within: bounds, using: &random)
    #expect(narrow.origin == bounds.origin)
    #expect(narrow.pose == .walking)

    let display = CGRect(x: 0, y: 0, width: 1500, height: 850)
    var restarted = CatDesktopMotion()
    restarted.reset(delay: 0)
    let start = CGPoint(x: 750, y: 400)
    let lateTick = restarted.advance(by: 30, from: start, within: display, using: &random)
    #expect(Self.contains(lateTick.origin, in: display))
    let displacement = hypot(lateTick.origin.x - start.x, lateTick.origin.y - start.y)
    #expect(displacement > 0)
    #expect(displacement <= 85 * 0.25 + 0.001)
  }

  @Test func ballBouncesInwardFromAnEdgeAndClearsAfterTheCatReachesIt() throws {
    var motion = CatDesktopMotion()
    var random = SeededRandom()
    let bounds = CGRect(x: -1440, y: 36, width: 1240, height: 700)
    let start = CGPoint(x: -216, y: 325)
    var origin = start
    var highestBounce: CGFloat = 0
    var reachedBall = false

    motion.throwBall(from: origin, within: bounds)
    let first = motion.advance(by: 0, from: origin, within: bounds, using: &random)
    let firstBall = try #require(first.ball)
    #expect(first.pose == .chasing)
    #expect(!first.facingRight)
    #expect(firstBall.position.x < start.x)

    for _ in 0..<60 {
      let frame = motion.advance(by: 0.04, from: origin, within: bounds, using: &random)
      #expect(Self.contains(frame.origin, in: bounds))
      #expect(frame.butterfly == nil)
      origin = frame.origin
      if let ball = frame.ball {
        #expect(Self.contains(ball.position, in: bounds))
        highestBounce = max(highestBounce, ball.lift)
        if frame.pose == .idle, ball.lift == 0 {
          reachedBall = abs(frame.origin.x - ball.position.x) <= 29
        }
      }
    }

    #expect(highestBounce > 45)
    #expect(reachedBall)
    #expect(origin.x < start.x - 180)
    #expect(!motion.isFetching)
    #expect(motion.advance(by: 0, from: origin, within: bounds, using: &random).ball == nil)
  }

  @Test func resettingABallThrowClearsItOnTheNextFrame() {
    var motion = CatDesktopMotion()
    var random = SeededRandom()
    let bounds = CGRect(x: 100, y: 40, width: 0, height: 0)
    motion.throwBall(from: bounds.origin, within: bounds)
    let frame = motion.advance(by: 0.2, from: bounds.origin, within: bounds, using: &random)
    #expect(frame.ball?.position == bounds.origin)
    #expect(frame.origin == bounds.origin)

    motion.reset()
    let reset = motion.advance(by: 0.2, from: bounds.origin, within: bounds, using: &random)
    #expect(!motion.isFetching)
    #expect(reset.ball == nil)
    #expect(reset.pose == .idle)
  }

  private static func contains(_ point: CGPoint, in bounds: CGRect) -> Bool {
    (bounds.minX...bounds.maxX).contains(point.x) && (bounds.minY...bounds.maxY).contains(point.y)
  }

  private struct SeededRandom: RandomNumberGenerator {
    private var seed: UInt64 = 0xbeef_01

    mutating func next() -> UInt64 {
      seed = 2_862_933_555_777_941_757 &* seed &+ 3_037_000_493
      return seed
    }
  }
}

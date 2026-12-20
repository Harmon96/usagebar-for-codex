import Foundation

struct CatDesktopMotionFrame {
  let origin: CGPoint
  let pose: CatDesktopPose
  let facingRight: Bool
  let animationFrame: Int
  let butterfly: CGPoint?
  let ball: CatDesktopBallFrame?
}

struct CatDesktopBallFrame {
  let position: CGPoint
  let lift: CGFloat
}

struct CatDesktopMotion {
  private enum Action {
    case walk, groom, roll, chase, fetch, earFlick, stretch, doze

    static let roamingActions: [Self] = [.walk, .earFlick, .groom, .stretch, .roll, .chase, .doze]
    static let stationaryActions: [Self] = [.earFlick, .stretch, .doze]

    var pose: CatDesktopPose {
      switch self {
      case .walk: .walking
      case .groom: .grooming
      case .roll: .rolling
      case .chase, .fetch: .chasing
      case .earFlick: .earFlick
      case .stretch: .stretching
      case .doze: .dozing
      }
    }

    var framesPerSecond: Double {
      switch self {
      case .walk: 9
      case .groom: 7
      case .roll: 7
      case .chase, .fetch: 12
      case .earFlick: 6
      case .stretch, .doze: 2
      }
    }

    func frame(at elapsed: TimeInterval) -> Int {
      let frame = Int(elapsed * framesPerSecond)
      return switch self {
      case .earFlick, .stretch: min(3, frame)
      default: frame
      }
    }
  }

  private struct Flight {
    var position: CGPoint
    var destination: CGPoint
  }

  private struct BallThrow {
    static let reach: CGFloat = 28
    static let flightDuration: TimeInterval = 0.88

    let start: CGPoint
    let destination: CGPoint

    func frame(at elapsed: TimeInterval) -> CatDesktopBallFrame {
      guard elapsed < Self.flightDuration else {
        return CatDesktopBallFrame(position: destination, lift: 0)
      }
      let progress = elapsed / Self.flightDuration
      let x = start.x + (destination.x - start.x) * progress * (2 - progress)
      let firstBounce = progress < 0.68
      let arc = firstBounce ? progress / 0.68 : (progress - 0.68) / 0.32
      let height: CGFloat = firstBounce ? 53 : 14
      return CatDesktopBallFrame(position: CGPoint(x: x, y: start.y), lift: 4 * height * arc * (1 - arc))
    }
  }

  private var action: Action?
  private var roaming = true
  private var deck = Action.roamingActions
  private var lastAction: Action?
  private var remaining: TimeInterval = 2.5
  private var elapsed: TimeInterval = 0
  private var facingRight = true
  private var walkDestination: CGPoint?
  private var flight: Flight?
  private var ballThrow: BallThrow?

  var isFetching: Bool { action == .fetch }
  var stationaryTickInterval: TimeInterval { 1 / max(4, 2 * (action?.framesPerSecond ?? 2)) }

  private var availableActions: [Action] { roaming ? Action.roamingActions : Action.stationaryActions }

  // Keep the action order when interrupted, so the cat still gets to its next activity.
  mutating func reset(delay: TimeInterval = 2.5, roaming: Bool? = nil) {
    if let roaming, roaming != self.roaming {
      self.roaming = roaming
      deck = availableActions
    }
    pause(for: delay.isFinite ? max(0, delay) : 2.5)
  }

  mutating func throwBall<R: RandomNumberGenerator>(
    from origin: CGPoint, within bounds: CGRect, using random: inout R
  ) {
    let area = Self.usableBounds(bounds, near: origin)
    let cat = Self.clamp(origin, to: area)
    let leftSpace = cat.x - area.minX
    let rightSpace = area.maxX - cat.x
    let minimumChaseDistance = BallThrow.reach * 2
    let direction: CGFloat =
      if leftSpace >= minimumChaseDistance, rightSpace >= minimumChaseDistance {
        Bool.random(using: &random) ? 1 : -1
      } else {
        rightSpace >= leftSpace ? 1 : -1
      }
    let start = Self.clamp(CGPoint(x: cat.x + direction * 25, y: cat.y), to: area)
    let destination = Self.clamp(CGPoint(x: cat.x + direction * 238, y: cat.y), to: area)
    pause(for: 2.05)
    ballThrow = BallThrow(start: start, destination: destination)
    action = .fetch
    if destination.x != cat.x { facingRight = direction > 0 }
  }

  mutating func advance<R: RandomNumberGenerator>(
    by seconds: TimeInterval, from origin: CGPoint, within bounds: CGRect, using random: inout R
  ) -> CatDesktopMotionFrame {
    let area = Self.usableBounds(bounds, near: origin)
    var position = Self.clamp(origin, to: area)
    // A delayed timer should resume the animation without jumping across the screen.
    var budget = seconds.isFinite ? min(0.25, max(0, seconds)) : 0
    while budget > 0 {
      if remaining <= 0 {
        if action == nil {
          beginAction(from: position, within: area, using: &random)
        } else {
          pause(for: Double.random(in: roaming ? 0.9...1.9 : 4...8, using: &random))
        }
      }
      let step = min(budget, remaining)
      let next = move(from: position, for: step, within: area, using: &random)
      if abs(next.x - position.x) > 0.01 { facingRight = next.x > position.x }
      position = next
      elapsed += step
      remaining -= step
      budget -= step
    }

    let ball = ballThrow?.frame(at: elapsed)
    let restingByBall =
      ball.map {
        elapsed >= BallThrow.flightDuration && Self.distance(from: position, to: $0.position) <= BallThrow.reach + 0.01
      } ?? false
    return CatDesktopMotionFrame(
      origin: position,
      pose: restingByBall ? .idle : action?.pose ?? .idle,
      facingRight: facingRight,
      animationFrame: restingByBall ? 0 : action?.frame(at: elapsed) ?? Int(elapsed * 3),
      butterfly: flight.map { Self.clamp($0.position, to: area) },
      ball: ball.map { CatDesktopBallFrame(position: Self.clamp($0.position, to: area), lift: $0.lift) }
    )
  }

  private mutating func pause(for delay: TimeInterval) {
    action = nil
    walkDestination = nil
    flight = nil
    ballThrow = nil
    remaining = delay
    elapsed = 0
  }

  private mutating func beginAction<R: RandomNumberGenerator>(
    from origin: CGPoint, within bounds: CGRect, using random: inout R
  ) {
    if deck.isEmpty {
      deck = availableActions.shuffled(using: &random)
      if deck.first == lastAction { deck.swapAt(0, 1) }
    }
    let next = deck.removeFirst()
    action = next
    lastAction = next
    elapsed = 0

    switch next {
    case .walk:
      let destination = Self.waypoint(within: bounds, awayFrom: origin, using: &random)
      let stop = Self.approach(from: origin, to: destination, by: 6.5 * 85)
      walkDestination = stop
      remaining = max(0.5, Self.distance(from: origin, to: stop) / 85)
    case .groom:
      remaining = Double.random(in: 2.3...3.2, using: &random)
    case .roll:
      remaining = Double.random(in: 1.8...2.6, using: &random)
    case .earFlick:
      remaining = 0.7
    case .stretch:
      remaining = 2
    case .doze:
      remaining = Double.random(in: 7...12, using: &random)
    case .chase:
      let direction: CGFloat = bounds.maxX - origin.x >= origin.x - bounds.minX ? 1 : -1
      let nearby = CGPoint(
        x: origin.x + direction * CGFloat.random(in: 75...150, using: &random),
        y: origin.y + CGFloat.random(in: -55...80, using: &random))
      let start = Self.clamp(nearby, to: bounds)
      flight = Flight(position: start, destination: Self.waypoint(within: bounds, awayFrom: start, using: &random))
      remaining = Double.random(in: 6.2...8, using: &random)
    case .fetch:
      break
    }
  }

  private mutating func move<R: RandomNumberGenerator>(
    from origin: CGPoint, for step: TimeInterval, within bounds: CGRect, using random: inout R
  ) -> CGPoint {
    switch action {
    case .walk:
      guard let walkDestination else { return origin }
      return Self.approach(from: origin, to: Self.clamp(walkDestination, to: bounds), by: 85 * step)
    case .chase:
      guard var flight else { return origin }
      flight.position = Self.clamp(flight.position, to: bounds)
      flight.destination = Self.clamp(flight.destination, to: bounds)
      flight.position = Self.approach(from: flight.position, to: flight.destination, by: 124 * step)
      if flight.position == flight.destination {
        flight.destination = Self.waypoint(within: bounds, awayFrom: flight.position, using: &random)
      }
      self.flight = flight
      let distance = Self.distance(from: origin, to: flight.position)
      return Self.approach(from: origin, to: flight.position, by: min(155 * step, max(0, distance - 22)))
    case .fetch:
      guard let ballThrow else { return origin }
      let target = Self.clamp(ballThrow.frame(at: elapsed + step).position, to: bounds)
      let distance = Self.distance(from: origin, to: target)
      return Self.approach(from: origin, to: target, by: min(185 * step, max(0, distance - BallThrow.reach)))
    case .groom, .roll, .earFlick, .stretch, .doze, nil:
      return origin
    }
  }

  private static func usableBounds(_ bounds: CGRect, near origin: CGPoint) -> CGRect {
    if !bounds.isNull, !bounds.isInfinite,
      bounds.minX.isFinite, bounds.maxX.isFinite, bounds.minY.isFinite, bounds.maxY.isFinite
    {
      return bounds.standardized
    }
    let point = CGPoint(x: origin.x.isFinite ? origin.x : 0, y: origin.y.isFinite ? origin.y : 0)
    return CGRect(origin: point, size: .zero)
  }

  private static func clamp(_ point: CGPoint, to bounds: CGRect) -> CGPoint {
    CGPoint(
      x: point.x.isFinite ? min(bounds.maxX, max(bounds.minX, point.x)) : bounds.minX,
      y: point.y.isFinite ? min(bounds.maxY, max(bounds.minY, point.y)) : bounds.minY
    )
  }

  private static func waypoint<R: RandomNumberGenerator>(
    within bounds: CGRect, awayFrom point: CGPoint, using random: inout R
  ) -> CGPoint {
    let first = CGPoint(
      x: CGFloat.random(in: bounds.minX...bounds.maxX, using: &random),
      y: CGFloat.random(in: bounds.minY...bounds.maxY, using: &random)
    )
    let minimum = min(90, max(bounds.width, bounds.height) / 3)
    guard distance(from: point, to: first) < minimum else { return first }
    let x = first.x > bounds.midX ? bounds.minX : bounds.maxX
    let y = first.y > bounds.midY ? bounds.minY : bounds.maxY
    return CGPoint(x: x, y: y)
  }

  private static func approach(from origin: CGPoint, to destination: CGPoint, by length: CGFloat) -> CGPoint {
    let distance = distance(from: origin, to: destination)
    guard distance > length else { return destination }
    let fraction = length / distance
    return CGPoint(
      x: origin.x + (destination.x - origin.x) * fraction,
      y: origin.y + (destination.y - origin.y) * fraction
    )
  }

  private static func distance(from origin: CGPoint, to destination: CGPoint) -> CGFloat {
    hypot(destination.x - origin.x, destination.y - origin.y)
  }
}

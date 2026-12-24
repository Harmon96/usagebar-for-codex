import AppKit
import Combine
import Foundation
import ServiceManagement
import SwiftUI

private let menuOpenRefreshThreshold: TimeInterval = 60
private let weeklyWindowDurationMinutes = 7 * 24 * 60
private let usageDashboardURL = URL(string: "https://chatgpt.com/codex/settings/usage")!
private let feedbackEmailURL = URL(string: "mailto:jaehyeok1584@gmail.com")!
  .appending(queryItems: [URLQueryItem(name: "subject", value: "\(AppIdentity.displayName) 피드백")])
private let persistedUsageSnapshotKey = "persistedUsageSnapshot"
private let refreshPolicyPreferenceKey = "refreshPolicy"
private let menuBarDisplayModePreferenceKey = "menuBarDisplayMode"

// 연속 실패 횟수에 맞는 재시도 간격을 계산하고 성공 시 초기화
struct RetryBackoffPolicy {
  private static let intervals: [TimeInterval] = [30, 2 * 60, 5 * 60]
  private var attempt = 0

  init() {}

  mutating func nextInterval() -> TimeInterval {
    let intervalIndex = min(attempt, Self.intervals.count - 1)
    attempt = min(attempt + 1, Self.intervals.count - 1)
    return Self.intervals[intervalIndex]
  }

  mutating func reset() {
    attempt = 0
  }
}

// 자동 갱신 간격 설정
enum RefreshPolicy: String, CaseIterable, Identifiable {
  case adaptive
  case oneMinute
  case twoMinutes
  case fiveMinutes
  case fifteenMinutes

  var id: String { rawValue }

  var title: String {
    switch self {
    case .adaptive: return "Adaptive"
    case .oneMinute: return "1분"
    case .twoMinutes: return "2분"
    case .fiveMinutes: return "5분"
    case .fifteenMinutes: return "15분"
    }
  }

  // 최근 사용량 변화 여부에 맞는 다음 갱신 간격 반환
  func interval(usageChanged: Bool) -> TimeInterval {
    switch self {
    case .adaptive: return usageChanged ? 60 : 5 * 60
    case .oneMinute: return 60
    case .twoMinutes: return 2 * 60
    case .fiveMinutes: return 5 * 60
    case .fifteenMinutes: return 15 * 60
    }
  }
}

// 메뉴바에 표시할 정보 밀도 설정
enum MenuBarDisplayMode: String, CaseIterable, Identifiable {
  case full
  case gaugeOnly
  case percentageOnly

  var id: String { rawValue }

  var title: String {
    switch self {
    case .full: return "게이지 + %"
    case .gaugeOnly: return "게이지만"
    case .percentageOnly: return "%만"
    }
  }
}

// Codex 앱 서버 응답의 사용량 창
struct RateLimitWindow: Decodable, Sendable {
  let usedPercent: Int
  let windowDurationMins: Int?
  let resetsAt: Int?

  var boundedUsedPercent: Int { min(100, max(0, usedPercent)) }
  var remainingPercentage: Int { 100 - boundedUsedPercent }
}

// Codex 앱 서버 응답의 사용량 요약
struct RateLimitSnapshot: Decodable, Sendable {
  let limitId: String?
  let limitName: String?
  let primary: RateLimitWindow?
  let secondary: RateLimitWindow?
  let planType: String?
  let rateLimitReachedType: String?
}

// Codex 사용량 전체 리셋 크레딧
struct RateLimitResetCredit: Decodable, Sendable {
  let status: String
  let expiresAt: Int?
}

// 사용 가능한 전체 리셋 크레딧 요약
struct RateLimitResetCredits: Decodable, Sendable {
  let availableCount: Int?
  let credits: [RateLimitResetCredit]?
}

// Codex 앱 서버의 사용량 응답
struct RateLimitsResponse: Decodable, Sendable {
  let rateLimits: RateLimitSnapshot
  let rateLimitsByLimitId: [String: RateLimitSnapshot]?
  let rateLimitResetCredits: RateLimitResetCredits?
}

// Codex 앱 서버 초기화 결과
struct InitializeResult: Decodable {
  let userAgent: String?
}

// JSON-RPC 초기화 응답 래퍼
struct InitializeResponse: Decodable {
  let id: Int?
  let result: InitializeResult?
}

// JSON-RPC 사용량 응답 래퍼
struct RateLimitResponseEnvelope: Decodable {
  let id: Int?
  let result: RateLimitsResponse?
  let error: RPCError?

  struct RPCError: Decodable {
    let message: String
  }
}

// 필요할 때 메뉴에 표시할 모델별 제한
struct ModelSpecificLimit: Codable, Sendable, Identifiable {
  let id: String
  let windowDurationMins: Int?
  let name: String
  let remainingPercentage: Int
  let resetAt: Date?
}

// 앱 재실행 시 복원할 마지막 정상 사용량
struct PersistedUsageSnapshot: Codable {
  let windowDurationMins: Int
  let remainingPercentage: Int
  let lastRefreshedAt: Date
  let resetAt: Date?
  let paceDescription: String
  let planType: String?
  let cliVersion: String?
  let availableResetCredits: Int
  let nearestResetCreditExpiry: Date?
  let modelSpecificLimits: [ModelSpecificLimit]
}

// 메뉴바에 반영할 Codex 사용량 스냅샷
struct CodexUsageSnapshot: Sendable {
  let usageWindow: RateLimitWindow
  let planType: String?
  let cliVersion: String?
  let availableResetCredits: Int
  let nearestResetCreditExpiry: Date?
  let modelSpecificLimits: [ModelSpecificLimit]
  var windows: [RateLimitWindow] = []
}

// 프로세스 I/O와 분리해 테스트할 수 있는 app-server 응답 해석
enum RateLimitParser {
  static func parseAppServerResponse(
    from outputData: Data
  ) throws -> (rateLimits: RateLimitsResponse, cliVersion: String?) {
    let decoder = JSONDecoder()
    var cliVersion: String?
    var rateLimitsResponse: RateLimitsResponse?
    for responseData in outputData.split(separator: 0x0A) {
      if let initializeResponse = try? decoder.decode(InitializeResponse.self, from: responseData),
        initializeResponse.id == 1,
        let userAgent = initializeResponse.result?.userAgent
      {
        cliVersion = parseCLIVersion(from: userAgent)
      }

      if let response = try? decoder.decode(RateLimitResponseEnvelope.self, from: responseData),
        response.id == 2
      {
        if let responseResult = response.result {
          rateLimitsResponse = responseResult
        } else if let error = response.error {
          switch error.message {
          case "chatgpt authentication required to read rate limits",
            "codex account authentication required to read rate limits":
            throw RateLimitFetchError.chatGPTLoginRequired
          default:
            throw RateLimitFetchError.appServerFailed
          }
        }
      }
    }

    guard let rateLimitsResponse else {
      throw RateLimitFetchError.invalidResponse
    }
    return (rateLimitsResponse, cliVersion)
  }

  // 앱 서버 user agent에서 Codex CLI 버전 추출
  static func parseCLIVersion(from userAgent: String) -> String? {
    guard let firstComponent = userAgent.split(separator: " ").first,
      let version = firstComponent.split(separator: "/").last,
      version.first?.isNumber == true
    else {
      return nil
    }
    return String(version)
  }

  // 주간 창을 우선하고, 없으면 기간이 확인되는 가장 긴 창 선택
  static func selectUsageWindow(from rateLimitSnapshot: RateLimitSnapshot) throws -> RateLimitWindow {
    let availableWindows = [rateLimitSnapshot.primary, rateLimitSnapshot.secondary]
      .compactMap { $0 }
      .filter { ($0.windowDurationMins ?? 0) > 0 }
    if let usageWindow = availableWindows.first(where: { $0.windowDurationMins == weeklyWindowDurationMinutes }) {
      return usageWindow
    }

    if let longestWindow = availableWindows.max(by: { ($0.windowDurationMins ?? 0) < ($1.windowDurationMins ?? 0) }) {
      return longestWindow
    }

    throw RateLimitFetchError.usageWindowNotFound
  }

  // 모델별로 가장 많이 소진된 창을 표시하고, 동률이면 더 긴 창 선택
  static func modelSpecificLimits(from response: RateLimitsResponse) -> [ModelSpecificLimit] {
    response.rateLimitsByLimitId?.compactMap { limitId, snapshot -> ModelSpecificLimit? in
      guard limitId != response.rateLimits.limitId, limitId != "codex",
        let window = [snapshot.primary, snapshot.secondary].compactMap({ $0 }).max(by: {
          if $0.usedPercent == $1.usedPercent {
            return ($0.windowDurationMins ?? 0) < ($1.windowDurationMins ?? 0)
          }
          return $0.usedPercent < $1.usedPercent
        }),
        window.usedPercent > 0 || snapshot.rateLimitReachedType != nil
      else {
        return nil
      }
      return ModelSpecificLimit(
        id: limitId,
        windowDurationMins: window.windowDurationMins,
        name: snapshot.limitName ?? limitId,
        remainingPercentage: window.remainingPercentage,
        resetAt: window.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
      )
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } ?? []
  }
}

// 선택된 창의 경과율과 실제 사용률을 비교하는 순수 계산 로직
enum UsagePaceCalculator {
  static func description(for usageWindow: RateLimitWindow, now: Date = Date()) -> String {
    guard let resetsAt = usageWindow.resetsAt,
      let windowDurationMins = usageWindow.windowDurationMins
    else {
      return "사용 속도 계산 불가"
    }

    let windowDuration = TimeInterval(windowDurationMins) * 60
    let windowStart = Date(timeIntervalSince1970: TimeInterval(resetsAt)).addingTimeInterval(-windowDuration)
    let elapsedDuration = now.timeIntervalSince(windowStart)
    guard elapsedDuration >= 60 * 60, windowDuration > 0 else {
      return "사용 속도 판단 중"
    }

    let elapsedPercent = max(0, min(100, elapsedDuration / windowDuration * 100))
    let usedPercent = usageWindow.boundedUsedPercent
    let paceDifference = Double(usedPercent) - elapsedPercent
    if paceDifference > 5 {
      return "기준보다 빠름 · 사용 \(usedPercent)% / 경과 \(Int(elapsedPercent.rounded()))%"
    }
    if paceDifference < -5 {
      return "여유 · 사용 \(usedPercent)% / 경과 \(Int(elapsedPercent.rounded()))%"
    }
    return "적정 · 사용 \(usedPercent)% / 경과 \(Int(elapsedPercent.rounded()))%"
  }
}

// 설치된 Codex 앱 서버에서 사용량을 조회
enum CodexRateLimitClient {
  static func fetchUsage() async -> Result<CodexUsageSnapshot, RateLimitFetchError> {
    let preferredPath = UserDefaults.standard.string(forKey: CodexCLI.executablePathPreferenceKey)
    return await Task.detached(priority: .utility) {
      do {
        guard let cli = CodexCLI.resolve(preferredPath: preferredPath) else {
          return .failure(RateLimitFetchError.codexExecutableNotFound)
        }
        return .success(try readUsage(using: cli))
      } catch let fetchError as RateLimitFetchError {
        return .failure(fetchError)
      } catch {
        return .failure(.appServerFailed)
      }
    }.value
  }

  // Codex 앱 서버 JSON-RPC 요청 실행
  static func readUsage(using cli: CodexCLI) throws -> CodexUsageSnapshot {
    let appServerProcess = Process()
    appServerProcess.executableURL = cli.executable
    appServerProcess.arguments = ["app-server", "--stdio"]
    appServerProcess.environment = cli.environment

    let outputData = try CodexAppServerTransport.exchange(appServerRequests(), with: appServerProcess)
    let parsedResponse = try RateLimitParser.parseAppServerResponse(from: outputData)
    let usageWindow = try RateLimitParser.selectUsageWindow(from: parsedResponse.rateLimits.rateLimits)
    let resetCredits = parsedResponse.rateLimits.rateLimitResetCredits
    let availableCredits =
      resetCredits?.credits?.filter {
        $0.status == "available"
      } ?? []

    return CodexUsageSnapshot(
      usageWindow: usageWindow,
      planType: parsedResponse.rateLimits.rateLimits.planType,
      cliVersion: parsedResponse.cliVersion,
      availableResetCredits: max(availableCredits.count, resetCredits?.availableCount ?? 0),
      nearestResetCreditExpiry:
        availableCredits
        .compactMap { $0.expiresAt }
        .min()
        .map { Date(timeIntervalSince1970: TimeInterval($0)) },
      modelSpecificLimits: RateLimitParser.modelSpecificLimits(from: parsedResponse.rateLimits),
      windows: [parsedResponse.rateLimits.rateLimits.primary, parsedResponse.rateLimits.rateLimits.secondary]
        .compactMap { $0 }
    )
  }

  // Codex 앱 서버 초기화와 사용량 요청 생성
  private static func appServerRequests() -> Data {
    let initializeRequest = """
      {"id":1,"method":"initialize","params":{"clientInfo":{"name":"WorkshopCat","version":"1.0.0"},"capabilities":null}}
      """
    let initializedNotification = """
      {"method":"initialized"}
      """
    let rateLimitRequest = """
      {"id":2,"method":"account/rateLimits/read","params":null}
      """
    return Data("\(initializeRequest)\n\(initializedNotification)\n\(rateLimitRequest)\n".utf8)
  }
}

// 선택된 사용량 창의 기간을 숫자와 함께 표시
struct UsageWindowPresentation {
  let durationMinutes: Int?

  var period: String {
    guard let durationMinutes, durationMinutes > 0 else { return "기간 미상" }
    if durationMinutes == weeklyWindowDurationMinutes { return "주간" }
    if durationMinutes.isMultiple(of: 60) { return "\(durationMinutes / 60)시간" }
    return "\(durationMinutes)분"
  }

  var remainingTitle: String {
    guard durationMinutes != nil else { return "사용량 확인 중" }
    return durationMinutes == weeklyWindowDurationMinutes ? "WEEKLY REMAINING" : "\(period) 잔여 사용량"
  }

  var resetTitle: String {
    guard durationMinutes != nil else { return "Reset" }
    return durationMinutes == weeklyWindowDurationMinutes ? "Weekly Reset" : "\(period) 리셋"
  }
}

enum UsageDataStatus {
  case loading
  case unavailable
  case live
  case stale
}

// Codex 잔여율을 메뉴바 상태로 관리
@MainActor
final class UsageStore: ObservableObject {
  @Published private(set) var remainingPercentage: Int?
  @Published private(set) var windowDurationMins: Int?
  @Published private(set) var lastRefreshedAt: Date?
  @Published private(set) var resetAt: Date?
  @Published private(set) var paceDescription = "사용 속도 계산 중"
  @Published private(set) var planType: String?
  @Published private(set) var cliVersion: String?
  @Published private(set) var availableResetCredits = 0
  @Published private(set) var nearestResetCreditExpiry: Date?
  @Published private(set) var modelSpecificLimits: [ModelSpecificLimit] = []
  @Published private(set) var windows: [RateLimitWindow] = []
  @Published private(set) var isStale = false
  @Published private(set) var lastErrorMessage: String?
  @Published private(set) var isRefreshing = false
  @Published private(set) var launchAtLoginEnabled = false
  @Published private(set) var launchAtLoginRequiresApproval = false
  @Published var refreshPolicy: RefreshPolicy
  @Published var menuBarDisplayMode: MenuBarDisplayMode

  private let userDefaults: UserDefaults
  private let fetchUsage: @Sendable () async -> Result<CodexUsageSnapshot, RateLimitFetchError>

  var windowPresentation: UsageWindowPresentation {
    UsageWindowPresentation(durationMinutes: windowDurationMins)
  }

  var dataStatus: UsageDataStatus {
    guard remainingPercentage != nil else {
      return isRefreshing || lastErrorMessage == nil ? .loading : .unavailable
    }
    return isStale ? .stale : .live
  }

  private var refreshTimer: Timer?
  private var retryTimer: Timer?
  private var retryBackoffPolicy = RetryBackoffPolicy()

  init(
    userDefaults: UserDefaults = .standard,
    fetchUsage: @escaping @Sendable () async -> Result<CodexUsageSnapshot, RateLimitFetchError> = {
      await CodexRateLimitClient.fetchUsage()
    },
    automaticallyRefresh: Bool = true
  ) {
    self.userDefaults = userDefaults
    self.fetchUsage = fetchUsage
    refreshPolicy =
      RefreshPolicy(
        rawValue: userDefaults.string(forKey: refreshPolicyPreferenceKey) ?? ""
      ) ?? .fiveMinutes
    menuBarDisplayMode =
      MenuBarDisplayMode(
        rawValue: userDefaults.string(forKey: menuBarDisplayModePreferenceKey) ?? ""
      ) ?? .full
    restorePersistedSnapshot()
    if automaticallyRefresh { refreshUsage() }
  }

  // Codex 앱 서버에서 최신 잔여율 조회
  @discardableResult
  func refreshUsage() -> Task<Void, Never>? {
    guard !isRefreshing else {
      return nil
    }

    isRefreshing = true
    let fetchUsage = self.fetchUsage
    return Task { [weak self] in
      let fetchResult = await fetchUsage()
      guard let self else {
        return
      }

      self.isRefreshing = false
      switch fetchResult {
      case .success(let usageSnapshot):
        let usageWindow = usageSnapshot.usageWindow
        let remainingPercentage = usageWindow.remainingPercentage
        let usageChanged = self.remainingPercentage != nil && self.remainingPercentage != remainingPercentage
        self.retryTimer?.invalidate()
        self.retryTimer = nil
        self.retryBackoffPolicy.reset()
        self.remainingPercentage = remainingPercentage
        self.windowDurationMins = usageWindow.windowDurationMins
        self.lastRefreshedAt = Date()
        self.resetAt = usageWindow.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        self.paceDescription = UsagePaceCalculator.description(for: usageWindow)
        self.planType = usageSnapshot.planType
        self.cliVersion = usageSnapshot.cliVersion
        self.availableResetCredits = usageSnapshot.availableResetCredits
        self.nearestResetCreditExpiry = usageSnapshot.nearestResetCreditExpiry
        self.modelSpecificLimits = usageSnapshot.modelSpecificLimits
        self.windows = usageSnapshot.windows
        self.isStale = false
        self.lastErrorMessage = nil
        self.persistCurrentSnapshot()
        self.scheduleNextRefresh(usageChanged: usageChanged)
      case .failure(let error):
        self.isStale = true
        self.lastErrorMessage = error.localizedDescription
        self.scheduleRetry()
      }
    }
  }

  // 메뉴를 열 때 최신성 기준을 넘긴 데이터인지 확인
  var shouldRefreshOnMenuOpen: Bool {
    guard !isRefreshing else {
      return false
    }
    guard let lastRefreshedAt else {
      return true
    }
    return Date().timeIntervalSince(lastRefreshedAt) >= menuOpenRefreshThreshold
  }

  // 잠자기 복귀 시 기존 값을 보존한 채 즉시 재검증
  func refreshAfterWake() {
    isStale = true
    refreshUsage()
  }

  // 사용자가 선택한 자동 갱신 정책 저장 및 적용
  func setRefreshPolicy(_ refreshPolicy: RefreshPolicy) {
    self.refreshPolicy = refreshPolicy
    userDefaults.set(refreshPolicy.rawValue, forKey: refreshPolicyPreferenceKey)
    scheduleNextRefresh(usageChanged: false)
  }

  // 사용자가 선택한 메뉴바 표시 모드 저장
  func setMenuBarDisplayMode(_ menuBarDisplayMode: MenuBarDisplayMode) {
    self.menuBarDisplayMode = menuBarDisplayMode
    userDefaults.set(menuBarDisplayMode.rawValue, forKey: menuBarDisplayModePreferenceKey)
  }

  // 시스템 로그인 항목 상태를 상세 화면에 반영
  func updateLaunchAtLoginState(enabled: Bool, requiresApproval: Bool) {
    launchAtLoginEnabled = enabled
    launchAtLoginRequiresApproval = requiresApproval
  }

  // 성공한 갱신 이후 선택한 정책으로 다음 조회 예약
  private func scheduleNextRefresh(usageChanged: Bool) {
    refreshTimer?.invalidate()
    let nextRefreshInterval = refreshPolicy.interval(usageChanged: usageChanged)
    refreshTimer = Timer.scheduledTimer(withTimeInterval: nextRefreshInterval, repeats: false) { [weak self] _ in
      Task { @MainActor in
        self?.refreshUsage()
      }
    }
  }

  // 일시적인 조회 실패에 단계형 간격으로 재시도 예약
  private func scheduleRetry() {
    guard retryTimer == nil else {
      return
    }
    let retryInterval = retryBackoffPolicy.nextInterval()
    retryTimer = Timer.scheduledTimer(withTimeInterval: retryInterval, repeats: false) { [weak self] _ in
      Task { @MainActor in
        self?.retryTimer = nil
        self?.refreshUsage()
      }
    }
  }

  // 마지막 정상 사용량을 앱 재실행용 캐시에 저장
  private func persistCurrentSnapshot() {
    guard let remainingPercentage, let lastRefreshedAt, let windowDurationMins else {
      return
    }
    let persistedSnapshot = PersistedUsageSnapshot(
      windowDurationMins: windowDurationMins,
      remainingPercentage: remainingPercentage,
      lastRefreshedAt: lastRefreshedAt,
      resetAt: resetAt,
      paceDescription: paceDescription,
      planType: planType,
      cliVersion: cliVersion,
      availableResetCredits: availableResetCredits,
      nearestResetCreditExpiry: nearestResetCreditExpiry,
      modelSpecificLimits: modelSpecificLimits
    )
    guard let snapshotData = try? JSONEncoder().encode(persistedSnapshot) else {
      return
    }
    userDefaults.set(snapshotData, forKey: persistedUsageSnapshotKey)
  }

  // 앱 시작 시 마지막 정상 사용량을 stale 상태로 복원
  private func restorePersistedSnapshot() {
    guard let snapshotData = userDefaults.data(forKey: persistedUsageSnapshotKey),
      let persistedSnapshot = try? JSONDecoder().decode(PersistedUsageSnapshot.self, from: snapshotData),
      persistedSnapshot.windowDurationMins > 0
    else {
      return
    }
    remainingPercentage = persistedSnapshot.remainingPercentage
    windowDurationMins = persistedSnapshot.windowDurationMins
    lastRefreshedAt = persistedSnapshot.lastRefreshedAt
    resetAt = persistedSnapshot.resetAt
    paceDescription = persistedSnapshot.paceDescription
    planType = persistedSnapshot.planType
    cliVersion = persistedSnapshot.cliVersion
    availableResetCredits = persistedSnapshot.availableResetCredits
    nearestResetCreditExpiry = persistedSnapshot.nearestResetCreditExpiry
    modelSpecificLimits = persistedSnapshot.modelSpecificLimits
    isStale = true
  }

}

// 메뉴바 버튼에 표시할 중립적인 사용량 게이지 생성
@MainActor
private enum StatusGaugeImage {
  static func make(remainingPercentage: Int?, isStale: Bool) -> NSImage {
    makeUsageRail(
      remainingPercentage: remainingPercentage,
      isStale: isStale,
      iconColor: .white
    )
  }

  // 앱 마크와 프리즘 글라스 프레임을 결합한 정적 게이지 생성
  private static func makeUsageRail(
    remainingPercentage: Int?,
    isStale: Bool,
    iconColor: NSColor
  ) -> NSImage {
    let imageSize = NSSize(width: 114, height: 18)
    let image = NSImage(size: imageSize, flipped: false) { drawingRect in
      let accentGradientColors = [
        NSColor(calibratedRed: 0.68, green: 0.24, blue: 1, alpha: 1),
        NSColor(calibratedRed: 0.1, green: 0.63, blue: 1, alpha: 1),
      ]
      let coreRect = NSRect(x: 0.5, y: 0.5, width: 17, height: 17)
      let innerCoreRect = coreRect.insetBy(dx: 1.25, dy: 1.25)
      let corePath = NSBezierPath(roundedRect: coreRect, xRadius: 5, yRadius: 5)
      let innerCorePath = NSBezierPath(roundedRect: innerCoreRect, xRadius: 3.75, yRadius: 3.75)
      NSGradient(colors: accentGradientColors.map { $0.withAlphaComponent(0.86) })?.draw(in: corePath, angle: 0)
      NSColor(calibratedWhite: 0.08, alpha: 0.94).setFill()
      innerCorePath.fill()
      NSColor.labelColor.withAlphaComponent(0.5).setStroke()
      corePath.lineWidth = 0.75
      corePath.stroke()

      drawUsageMark(in: NSRect(x: 2.9, y: 2.9, width: 12.2, height: 12.2), color: iconColor)

      let connectorPath = NSBezierPath(ovalIn: NSRect(x: 19.1, y: drawingRect.midY - 1.3, width: 2.6, height: 2.6))
      let connectorColors =
        isStale
        ? [NSColor.systemOrange.withAlphaComponent(0.92), NSColor.systemYellow.withAlphaComponent(0.82)]
        : accentGradientColors.map { $0.withAlphaComponent(0.72) }
      NSGradient(colors: connectorColors)?.draw(in: connectorPath, angle: 0)
      let connectorCorePath = NSBezierPath(
        ovalIn: NSRect(x: 19.85, y: drawingRect.midY - 0.55, width: 1.1, height: 1.1)
      )
      iconColor.withAlphaComponent(0.8).setFill()
      connectorCorePath.fill()

      let outerRect = NSRect(x: 24, y: 1.5, width: 89.5, height: 15)
      let middleRect = outerRect.insetBy(dx: 1.2, dy: 1.2)
      let innerRect = outerRect.insetBy(dx: 3, dy: 3)
      let outerPath = NSBezierPath(roundedRect: outerRect, xRadius: 7.5, yRadius: 7.5)
      let middlePath = NSBezierPath(roundedRect: middleRect, xRadius: 6.3, yRadius: 6.3)
      let innerPath = NSBezierPath(roundedRect: innerRect, xRadius: 4.5, yRadius: 4.5)

      NSGradient(colors: accentGradientColors.map { $0.withAlphaComponent(0.46) })?.draw(in: outerPath, angle: 0)
      NSColor.windowBackgroundColor.withAlphaComponent(0.82).setFill()
      middlePath.fill()
      NSColor.labelColor.withAlphaComponent(0.17).setFill()
      innerPath.fill()

      if let remainingPercentage, remainingPercentage > 0 {
        let fillWidth = innerRect.width * CGFloat(remainingPercentage) / 100
        let fillRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: fillWidth, height: innerRect.height)
        let fillRadius = min(innerRect.height / 2, fillWidth / 2)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: fillRadius, yRadius: fillRadius)
        let gradientColors = gradientColors(for: remainingPercentage)

        NSGraphicsContext.saveGraphicsState()
        innerPath.addClip()
        fillPath.addClip()
        let fillGlow = NSShadow()
        fillGlow.shadowColor = gradientColors.last?.withAlphaComponent(0.78)
        fillGlow.shadowBlurRadius = 5
        fillGlow.shadowOffset = .zero
        fillGlow.set()
        NSGradient(colors: gradientColors)?.draw(
          from: NSPoint(x: innerRect.minX, y: drawingRect.midY),
          to: NSPoint(x: fillRect.maxX, y: drawingRect.midY),
          options: []
        )
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        innerPath.addClip()
        fillPath.addClip()
        NSGradient(
          colors: [
            NSColor.white.withAlphaComponent(0.25),
            NSColor.clear,
            NSColor.black.withAlphaComponent(0.2),
          ]
        )?.draw(
          from: NSPoint(x: drawingRect.midX, y: innerRect.maxY),
          to: NSPoint(x: drawingRect.midX, y: innerRect.minY),
          options: []
        )
        NSGraphicsContext.restoreGraphicsState()

        let sheenEndX = min(fillRect.maxX - 2.5, innerRect.maxX - 3)
        if sheenEndX > innerRect.minX + 4 {
          NSGraphicsContext.saveGraphicsState()
          innerPath.addClip()
          let sheenPath = NSBezierPath()
          sheenPath.move(to: NSPoint(x: innerRect.minX + 4, y: innerRect.maxY - 1.15))
          sheenPath.line(to: NSPoint(x: sheenEndX, y: innerRect.maxY - 1.15))
          sheenPath.lineWidth = 0.7
          NSColor.white.withAlphaComponent(0.62).setStroke()
          sheenPath.stroke()
          NSGraphicsContext.restoreGraphicsState()
        }

        if fillWidth >= 9 {
          let energyHeadX = min(fillRect.maxX - 3.25, innerRect.maxX - 3.25)
          let haloPath = NSBezierPath(ovalIn: NSRect(x: energyHeadX - 3, y: drawingRect.midY - 3, width: 6, height: 6))
          NSColor.white.withAlphaComponent(0.18).setFill()
          haloPath.fill()

          NSGraphicsContext.saveGraphicsState()
          let energyHeadPath = NSBezierPath(
            ovalIn: NSRect(x: energyHeadX - 1.35, y: drawingRect.midY - 1.35, width: 2.7, height: 2.7)
          )
          let energyHeadGlow = NSShadow()
          energyHeadGlow.shadowColor = NSColor.white.withAlphaComponent(0.95)
          energyHeadGlow.shadowBlurRadius = 4
          energyHeadGlow.shadowOffset = .zero
          energyHeadGlow.set()
          NSColor.white.setFill()
          energyHeadPath.fill()
          NSGraphicsContext.restoreGraphicsState()
        }
      }

      NSColor.labelColor.withAlphaComponent(0.42).setStroke()
      outerPath.lineWidth = 0.8
      outerPath.stroke()
      NSColor.white.withAlphaComponent(0.17).setStroke()
      middlePath.lineWidth = 0.55
      middlePath.stroke()

      let upperAccentPath = NSBezierPath()
      upperAccentPath.move(to: NSPoint(x: outerRect.minX + 10, y: outerRect.maxY - 1.15))
      upperAccentPath.line(to: NSPoint(x: outerRect.maxX - 10, y: outerRect.maxY - 1.15))
      upperAccentPath.lineWidth = 0.55
      NSColor.white.withAlphaComponent(0.2).setStroke()
      upperAccentPath.stroke()

      let lowerAccentPath = NSBezierPath()
      lowerAccentPath.move(to: NSPoint(x: outerRect.minX + 8, y: outerRect.minY + 1.15))
      lowerAccentPath.line(to: NSPoint(x: outerRect.maxX - 8, y: outerRect.minY + 1.15))
      lowerAccentPath.lineWidth = 0.5
      NSColor.labelColor.withAlphaComponent(0.16).setStroke()
      lowerAccentPath.stroke()
      return true
    }
    image.isTemplate = false
    return image
  }

  // 심볼의 이미지 여백 없이 프레임 중심에 게이지 마크를 직접 그린다.
  private static func drawUsageMark(in iconRect: NSRect, color: NSColor) {
    let center = NSPoint(x: iconRect.midX, y: iconRect.midY)
    let radius = min(iconRect.width, iconRect.height) / 2 - 1
    color.setStroke()
    color.setFill()
    let rim = NSBezierPath(
      ovalIn: NSRect(
        x: center.x - radius, y: center.y - radius,
        width: radius * 2, height: radius * 2
      ))
    rim.lineWidth = 1
    rim.stroke()

    for degrees in [0.0, 45, 90, 135, 180, 225, 315] {
      let angle = degrees * .pi / 180
      let dotRadius: CGFloat = 0.55
      let dotCenter = NSPoint(
        x: center.x + cos(angle) * radius * 0.68,
        y: center.y + sin(angle) * radius * 0.68
      )
      NSBezierPath(
        ovalIn: NSRect(
          x: dotCenter.x - dotRadius, y: dotCenter.y - dotRadius,
          width: dotRadius * 2, height: dotRadius * 2
        )
      ).fill()
    }
    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: NSPoint(x: center.x + radius * 0.4, y: center.y + radius * 0.4))
    needle.lineWidth = 1
    needle.lineCapStyle = .round
    needle.stroke()
    NSBezierPath(ovalIn: NSRect(x: center.x - 0.85, y: center.y - 0.85, width: 1.7, height: 1.7)).fill()
  }

  // 잔여율에 맞는 게이지 그라데이션 반환
  private static func gradientColors(for remainingPercentage: Int) -> [NSColor] {
    if remainingPercentage <= 20 {
      return [.systemOrange, .systemRed]
    }

    return [
      NSColor(calibratedRed: 0.68, green: 0.24, blue: 1, alpha: 1),
      NSColor(calibratedRed: 0.2, green: 0.43, blue: 1, alpha: 1),
      NSColor(calibratedRed: 0.03, green: 0.78, blue: 1, alpha: 1),
      NSColor(calibratedRed: 0.18, green: 1, blue: 0.68, alpha: 1),
    ]
  }
}

// 선택된 기간의 잔여율을 정적인 프리즘 바 형태로 표시
private struct UsageGauge: View {
  let remainingPercentage: Int?
  let period: String
  var customColor: Color? = nil

  private var gaugeColors: [Color] {
    if let remainingPercentage, remainingPercentage <= 20 {
      return [.orange, .red]
    }
    if let customColor {
      return [customColor.opacity(0.5), customColor.opacity(0.8), customColor]
    }
    return [
      Color(red: 0.68, green: 0.24, blue: 1),
      Color(red: 0.20, green: 0.43, blue: 1),
      Color(red: 0.03, green: 0.78, blue: 1),
      Color(red: 0.18, green: 1, blue: 0.68),
    ]
  }

  var body: some View {
    GeometryReader { geometry in
      let normalizedPercentage = CGFloat(max(0, min(100, remainingPercentage ?? 0))) / 100
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color.primary.opacity(0.08))
          .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))

        Capsule()
          .fill(LinearGradient(colors: gaugeColors, startPoint: .leading, endPoint: .trailing))
          .frame(width: max(0, geometry.size.width * normalizedPercentage))
          .shadow(color: (gaugeColors.last ?? .clear).opacity(0.5), radius: 7)
          .overlay(alignment: .top) {
            Capsule()
              .fill(Color.white.opacity(0.28))
              .frame(height: 1)
              .padding(.horizontal, 5)
              .padding(.top, 2)
          }
          .clipShape(Capsule())
      }
    }
    .frame(height: 12)
    .accessibilityLabel("\(period) 잔여율")
    .accessibilityValue(remainingPercentage.map { "\($0)%" } ?? "확인 중")
  }
}

// reset과 pace 정보를 동일한 시각 위계의 카드로 표시
private struct UsageMetricCard: View {
  let title: String
  let value: String
  let symbolName: String
  let tint: Color

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Label(title.uppercased(), systemImage: symbolName)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
      Text(value)
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(.primary)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
    .padding(11)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(tint.opacity(0.08))
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(tint.opacity(0.18), lineWidth: 1)
        )
    )
  }
}

// Codex 사용량과 설정을 보여주는 compact popover
@MainActor
private struct UsagePopoverView: View {
  @ObservedObject var usageStore: UsageStore
  @ObservedObject var claudeMenu: ClaudeUsageMenu
  @StateObject private var analyticsStore = UsageAnalyticsStore()
  @ObservedObject var catStore: CatCollectionStore
  @AppStorage("usageGaugeColorHex") private var gaugeColorHex = ""
  @AppStorage(claudeUsageEnabledPreferenceKey) private var claudeUsageEnabled = false
  @State private var showingColorEditor = false
  let onSetClaudeUsageEnabled: (Bool) -> Void
  let onToggleLaunchAtLogin: () -> Void
  let onOpenDashboard: () -> Void
  let onQuit: () -> Void
  let onOpenSetup: () -> Void

  private var planDescription: String {
    guard let planType = usageStore.planType, !planType.isEmpty else {
      return "확인 중"
    }
    return planType.prefix(1).uppercased() + planType.dropFirst()
  }

  private var paceTint: Color {
    if usageStore.paceDescription.hasPrefix("기준보다 빠름") {
      return .orange
    }
    if usageStore.paceDescription.hasPrefix("여유") {
      return .mint
    }
    return .blue
  }

  var body: some View {
    VStack(spacing: 13) {
      header
      if !catStore.enabled {
        Button(catStore.state.startedAt == nil ? "고양이 수집 시작" : "고양이 수집 다시 켜기") {
          catStore.setEnabled(true)
        }
        .buttonStyle(.bordered)
        Button("도구 연결 안내", action: onOpenSetup)
          .buttonStyle(.borderless)
        if let error = catStore.error {
          Text(error).font(.caption).foregroundStyle(.secondary)
          Button("고양이 백업 복원") {
            let panel = NSOpenPanel()
            panel.message = "\(AppIdentity.displayName) 백업 파일을 선택하세요."
            if panel.runModal() == .OK, let url = panel.url {
              catStore.restore(from: url)
            }
          }
        } else if catStore.state.startedAt != nil {
          Text("다시 켜면 저장된 수집 기록에서 이어서 시작하고, 켠 뒤의 사용량부터 성장에 반영합니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      usageCard

      codexWindowsCard

      if claudeUsageEnabled {
        ClaudeUsagePopover(menu: claudeMenu)
          .padding(12)
          .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
      }

      HStack(alignment: .top, spacing: 9) {
        UsageMetricCard(
          title: usageStore.windowPresentation.resetTitle,
          value: usageStore.resetAt.map(formatDate) ?? "확인 중",
          symbolName: "calendar.badge.clock",
          tint: .purple
        )
        UsageMetricCard(
          title: "Pace",
          value: usageStore.paceDescription,
          symbolName: "gauge.with.dots.needle.50percent",
          tint: paceTint
        )
      }

      if usageStore.availableResetCredits > 0 || !usageStore.modelSpecificLimits.isEmpty {
        supplementalUsage
      }

      UsageAnalyticsView(store: analyticsStore, compact: true)
        .frame(height: 340)
        .task { await analyticsStore.refresh() }

      statusFooter
      Divider().opacity(0.55)
      settings
      actions
    }
    .padding(16)
    .frame(width: 344)
    .background(.ultraThinMaterial)
  }

  private var header: some View {
    HStack(spacing: 10) {
      Image(systemName: "gauge.with.dots.needle.50percent")
        .font(.system(size: 19, weight: .semibold))
        .frame(width: 21, height: 21)
        .foregroundStyle(.primary)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: AppIdentity.displayName)
          .font(.system(size: 13, weight: .bold, design: .rounded))
          .accessibilityAddTraits(.isHeader)
        Text("Codex 남은 사용량")
          .font(.system(size: 10, weight: .medium))
          .foregroundStyle(.secondary)
      }
      Spacer()
      Text(planDescription.uppercased())
        .font(.system(size: 9, weight: .bold, design: .rounded))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.purple.opacity(0.14)))
        .overlay(Capsule().stroke(Color.purple.opacity(0.3), lineWidth: 1))
    }
  }

  private var usageCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 5) {
            Text(usageStore.windowPresentation.remainingTitle)
              .font(.system(size: 10, weight: .semibold))
              .foregroundStyle(.secondary)
            Button {
              showingColorEditor.toggle()
            } label: {
              Circle()
                .fill(GaugeColor.color(hex: gaugeColorHex) ?? .purple)
                .overlay(Circle().stroke(Color.primary.opacity(0.2), lineWidth: 1))
                .frame(width: 12, height: 12)
                .padding(3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("진행 막대 색상 변경")
            .help("진행 막대 색상 변경")
            .popover(isPresented: $showingColorEditor, arrowEdge: .trailing) {
              GaugeColorEditor(hex: $gaugeColorHex)
            }
          }
          HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(usageStore.remainingPercentage.map(String.init) ?? "—")
              .font(.system(size: 38, weight: .bold, design: .rounded))
            Text("%")
              .font(.system(size: 17, weight: .bold, design: .rounded))
              .foregroundStyle(.secondary)
          }
        }
        Spacer()
        staleBadge
      }
      UsageGauge(
        remainingPercentage: usageStore.remainingPercentage,
        period: usageStore.windowPresentation.period,
        customColor: GaugeColor.color(hex: gaugeColorHex)
      )
    }
    .padding(14)
    .background(
      RoundedRectangle(cornerRadius: 15, style: .continuous)
        .fill(Color.primary.opacity(0.045))
        .overlay(
          RoundedRectangle(cornerRadius: 15, style: .continuous)
            .stroke(
              LinearGradient(
                colors: [Color.purple.opacity(0.38), Color.cyan.opacity(0.22), Color.mint.opacity(0.2)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              ),
              lineWidth: 1
            )
        )
    )
  }

  private var codexWindowsCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Codex 사용량").font(.headline)
      let windows = usageStore.windows.filter { $0.windowDurationMins == 300 || $0.windowDurationMins == 10_080 }
        .sorted { ($0.windowDurationMins ?? 0) < ($1.windowDurationMins ?? 0) }
      if windows.isEmpty {
        Text("사용량을 기다리는 중입니다.").foregroundStyle(.secondary)
      } else {
        ForEach(Array(windows.enumerated()), id: \.offset) { _, window in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(window.windowDurationMins == 300 ? "5시간" : "주간")
              Spacer()
              Text("잔여 \(window.remainingPercentage)%").fontWeight(.semibold)
            }
            ProgressView(value: Double(window.remainingPercentage), total: 100)
            if let reset = window.resetsAt {
              Text(
                "리셋 \(Date(timeIntervalSince1970: TimeInterval(reset)).formatted(date: .abbreviated, time: .shortened))"
              )
              .font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
      if usageStore.isStale {
        Text("마지막으로 받은 사용량입니다. 갱신을 확인해 주세요.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
  }

  @ViewBuilder
  private var staleBadge: some View {
    switch usageStore.dataStatus {
    case .loading:
      Label("확인 중", systemImage: "clock")
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(.secondary)
    case .unavailable:
      Label("조회 실패", systemImage: "exclamationmark.circle.fill")
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(.orange)
    case .stale:
      Label("STALE", systemImage: "exclamationmark.circle.fill")
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(.orange)
    case .live:
      Label("LIVE", systemImage: "checkmark.circle.fill")
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color(red: 0.08, green: 0.38, blue: 0.28)))
    }
  }

  private var supplementalUsage: some View {
    VStack(alignment: .leading, spacing: 8) {
      if usageStore.availableResetCredits > 0 {
        HStack {
          Label("무료 전체 리셋", systemImage: "arrow.counterclockwise.circle.fill")
          Spacer()
          Text("\(usageStore.availableResetCredits)회")
            .fontWeight(.bold)
        }
        .font(.system(size: 11, weight: .medium))
        if let expiry = usageStore.nearestResetCreditExpiry {
          Text("가장 가까운 만료 · \(formatDate(expiry))")
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
      }

      ForEach(usageStore.modelSpecificLimits) { modelLimit in
        HStack {
          Text("\(modelLimit.name) · \(UsageWindowPresentation(durationMinutes: modelLimit.windowDurationMins).period)")
          Spacer()
          Text("\(modelLimit.remainingPercentage)%")
            .fontWeight(.bold)
        }
        .font(.system(size: 11, weight: .medium))
      }
    }
    .padding(11)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
  }

  private var statusFooter: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Label(lastRefreshDescription(), systemImage: "clock")
        Spacer()
        if let cliVersion = usageStore.cliVersion {
          Text("CLI \(cliVersion)")
        }
      }
      if let lastErrorMessage = usageStore.lastErrorMessage {
        Text(lastErrorMessage)
          .foregroundStyle(.orange)
          .lineLimit(2)
      }
    }
    .font(.system(size: 10, weight: .medium))
    .foregroundStyle(.secondary)
  }

  private var settings: some View {
    VStack(spacing: 9) {
      HStack {
        Label("자동 갱신", systemImage: "arrow.triangle.2.circlepath")
        Spacer()
        Picker("", selection: refreshPolicyBinding) {
          ForEach(RefreshPolicy.allCases) { refreshPolicy in
            Text(refreshPolicy.title).tag(refreshPolicy)
          }
        }
        .labelsHidden()
        .frame(width: 104)
      }

      HStack {
        Label("메뉴바 표시", systemImage: "menubar.rectangle")
        Spacer()
        Picker("", selection: displayModeBinding) {
          ForEach(MenuBarDisplayMode.allCases) { displayMode in
            Text(displayMode.title).tag(displayMode)
          }
        }
        .labelsHidden()
        .frame(width: 104)
      }

      Toggle("Claude 사용량 표시", isOn: $claudeUsageEnabled)
        .onChange(of: claudeUsageEnabled) { _, enabled in onSetClaudeUsageEnabled(enabled) }

      Button(action: onToggleLaunchAtLogin) {
        HStack {
          Label("로그인 시 자동 실행", systemImage: "power")
          Spacer()
          Image(systemName: usageStore.launchAtLoginEnabled ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(usageStore.launchAtLoginEnabled ? Color.mint : Color.secondary)
        }
      }
      .buttonStyle(.plain)

      if usageStore.launchAtLoginRequiresApproval {
        Text("macOS 시스템 설정에서 로그인 항목 승인이 필요합니다.")
          .font(.system(size: 10, weight: .medium))
          .foregroundStyle(.orange)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .font(.system(size: 11, weight: .medium))
  }

  private var actions: some View {
    HStack(spacing: 8) {
      Button(usageStore.isRefreshing ? "갱신 중" : "새로고침") {
        usageStore.refreshUsage()
      }
      .disabled(usageStore.isRefreshing)
      Button("Usage 열기", action: onOpenDashboard)
      Spacer()
      Button("종료", action: onQuit)
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
  }

  private var refreshPolicyBinding: Binding<RefreshPolicy> {
    Binding(
      get: { usageStore.refreshPolicy },
      set: { usageStore.setRefreshPolicy($0) }
    )
  }

  private var displayModeBinding: Binding<MenuBarDisplayMode> {
    Binding(
      get: { usageStore.menuBarDisplayMode },
      set: { usageStore.setMenuBarDisplayMode($0) }
    )
  }

  // 날짜를 현재 시간대의 명확한 시각으로 표시
  private func formatDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy.MM.dd (E) HH:mm"
    return formatter.string(from: date)
  }

  // 마지막 정상 갱신 시각 문구 생성
  private func lastRefreshDescription() -> String {
    guard let lastRefreshedAt = usageStore.lastRefreshedAt else {
      return "마지막 갱신 확인 중"
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.timeZone = .current
    formatter.dateFormat = "MM.dd HH:mm:ss"
    return "마지막 갱신 \(formatter.string(from: lastRefreshedAt))"
  }

}

// 앱 실행과 메뉴바 상태 항목을 관리
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let usageStore = UsageStore()
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let usagePopover = NSPopover()
  private let claudeMenu = ClaudeUsageMenu()
  private let catStore = CatCollectionStore()
  private lazy var catDesktop = CatDesktopController(
    store: catStore, onOpen: { [weak self] in self?.showUsagePopover() })
  private var catObservation: AnyCancellable?
  private var catVisibilityObservation: AnyCancellable?
  private var catScanTimer: Timer?
  private var catAnimationTimer: Timer?
  private var catFrame = 0
  private var setupWindow: NSWindow?
  private var gaugeStateCancellable: AnyCancellable?
  private var claudeStateCancellable: AnyCancellable?
  private var appearanceObservation: NSKeyValueObservation?

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    catStore.startOnFirstLaunch()
    configureStatusItem()
    configurePopover()
    observeUsageStore()
    configureSystemObservers()
    updateLaunchAtLoginState()
    claudeMenu.setEnabled(UserDefaults.standard.bool(forKey: claudeUsageEnabledPreferenceKey))
    catObservation = catStore.$state.receive(on: RunLoop.main).sink { [weak self] _ in
      self?.updateCatAnimation()
      self?.redrawStatusItem()
    }
    catVisibilityObservation = catStore.$state.map(\.enabled).removeDuplicates()
      .receive(on: RunLoop.main).sink { [weak self] _ in self?.catDesktop.syncVisibility() }
    catScanTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refreshCats() }
    }
    refreshCats()
  }

  func applicationWillTerminate(_ notification: Notification) {
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    appearanceObservation?.invalidate()
    catScanTimer?.invalidate()
    catAnimationTimer?.invalidate()
  }

  // 게이지와 숫자가 포함된 메뉴바 항목 구성
  private func configureStatusItem() {
    statusItem.autosaveName = "CodexUsageMenuBarStatusItem"
    guard let statusButton = statusItem.button else {
      return
    }

    statusButton.target = self
    statusButton.action = #selector(handleStatusItemClick)
    statusButton.sendAction(on: [.leftMouseUp, .rightMouseUp])
    statusButton.imagePosition = .imageLeft
    updateStatusItem(
      remainingPercentage: usageStore.remainingPercentage,
      windowDurationMins: usageStore.windowDurationMins,
      isStale: usageStore.isStale,
      displayMode: usageStore.menuBarDisplayMode
    )
    statusItem.isVisible = true
  }

  // 사용량 상세 화면을 정적인 compact popover로 구성
  private func configurePopover() {
    usagePopover.behavior = .transient
    usagePopover.animates = false
    usagePopover.contentSize = NSSize(width: 344, height: 820)
    usagePopover.contentViewController = NSHostingController(
      rootView: CatPopoverRoot(
        catStore: catStore,
        usage: AnyView(
          UsagePopoverView(
            usageStore: usageStore,
            claudeMenu: claudeMenu,
            catStore: catStore,
            onSetClaudeUsageEnabled: { [weak self] in self?.claudeMenu.setEnabled($0) },
            onToggleLaunchAtLogin: { [weak self] in self?.toggleLaunchAtLogin() },
            onOpenDashboard: { NSWorkspace.shared.open(usageDashboardURL) },
            onQuit: { NSApp.terminate(nil) },
            onOpenSetup: { [weak self] in self?.showSetup() }
          )),
        onToggleDesktop: { [weak self] in self?.catDesktop.toggle() },
        onOpenSetup: { [weak self] in self?.showSetup() }
      )
    )
  }

  private func showSetup() {
    if usageStore.shouldRefreshOnMenuOpen { usageStore.refreshUsage() }
    if setupWindow?.isVisible != true { claudeMenu.resetConnectionCheck() }
    claudeMenu.refresh()
    if setupWindow == nil {
      let height = min(610, max(400, (NSScreen.main?.visibleFrame.height ?? 660) - 50))
      let size = NSSize(width: 410, height: height)
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
      window.title = "\(AppIdentity.displayName) · 도구 연결"
      window.contentMinSize = NSSize(width: 360, height: 400)
      window.isReleasedWhenClosed = false
      let hosting = NSHostingController(
        rootView: UsageBarSetupContent(
          usageStore: usageStore,
          claudeMenu: claudeMenu,
          onEnableClaude: { [weak self] in self?.enableClaudeFromSetup() },
          onClose: { [weak window] in window?.close() }
        ))
      hosting.sizingOptions = []
      window.contentViewController = hosting
      window.setContentSize(size)
      window.center()
      setupWindow = window
    }
    usagePopover.performClose(nil)
    NSApp.activate(ignoringOtherApps: true)
    setupWindow?.makeKeyAndOrderFront(nil)
  }

  private func enableClaudeFromSetup() {
    UserDefaults.standard.set(true, forKey: claudeUsageEnabledPreferenceKey)
    claudeMenu.setEnabled(true)
    catStore.setProvider(.claude, true)
  }

  // 사용량 변경을 메뉴바 게이지에 반영
  private func observeUsageStore() {
    claudeStateCancellable = Publishers.CombineLatest(claudeMenu.$snapshot, claudeMenu.$enabled)
      .receive(on: RunLoop.main)
      .sink { [weak self] _, _ in self?.redrawStatusItem() }
    gaugeStateCancellable = Publishers.CombineLatest4(
      usageStore.$remainingPercentage,
      usageStore.$windowDurationMins,
      usageStore.$isStale,
      usageStore.$menuBarDisplayMode
    )
    .receive(on: RunLoop.main)
    .sink { [weak self] remainingPercentage, windowDurationMins, isStale, displayMode in
      self?.updateStatusItem(
        remainingPercentage: remainingPercentage,
        windowDurationMins: windowDurationMins,
        isStale: isStale,
        displayMode: displayMode
      )
    }
  }

  // 게이지 이미지와 오른쪽 잔여율 숫자 갱신
  private func updateStatusItem(
    remainingPercentage: Int?,
    windowDurationMins: Int?,
    isStale: Bool,
    displayMode: MenuBarDisplayMode
  ) {
    guard let statusButton = statusItem.button else {
      return
    }

    let percentageText = remainingPercentage.map { "\($0)%" } ?? "—"
    let staleDescription = isStale && remainingPercentage != nil ? " · 데이터가 오래됨" : ""
    if claudeMenu.enabled {
      let snapshot = claudeMenu.snapshot?.active(at: .now)
      let window = snapshot?.sevenDay ?? snapshot?.fiveHour
      let claudeText = window.map { "\($0.remainingPercentage)%" } ?? "—"
      let period = snapshot?.sevenDay == nil ? "5시간" : "주간"
      let codexPeriod = windowDurationMins.map { UsageWindowPresentation(durationMinutes: $0).period } ?? "기간 확인 중"
      statusButton.image = nil
      statusButton.imagePosition = .noImage
      statusButton.attributedTitle = providerStatusTitle(claude: claudeText, codex: percentageText)
      let claudeDescription = window == nil ? "사용량 대기 중" : "\(period) 잔여 \(claudeText)"
      let description = "Codex \(codexPeriod) 잔여 \(percentageText)\(staleDescription) · Claude \(claudeDescription)"
      statusButton.toolTip = description
      statusButton.setAccessibilityLabel(description)
      return
    }
    if catStore.enabled && catStore.state.display != .original {
      let cat = catStore.displayedCat
      let kind = cat.flatMap { CatCatalog.kind($0.kindID) }
      statusButton.image = CatArt.image(
        kind: kind, coat: cat?.coat ?? 0, adult: catStore.displayedCatIsAdult, shiny: cat?.shiny ?? false,
        frame: catFrame, size: 16)
      statusButton.imagePosition = catStore.state.display == .catOnly ? .imageOnly : .imageLeft
      statusButton.attributedTitle =
        catStore.state.display == .catOnly
        ? NSAttributedString(string: "")
        : makePercentageTitle(remainingPercentage: remainingPercentage, foregroundColor: .white)
      let name = cat?.name ?? "고양이를 기다리는 중"
      let percent = Int(100 * catStore.state.progress / catStore.state.target)
      let growth = catStore.state.active.map { "\($0.name) 성장" } ?? "새 고양이 발견까지"
      let description = ["\(name)", "\(growth) \(percent)%", "Codex 잔여 \(percentageText)\(staleDescription)"]
        .joined(separator: " · ")
      statusButton.toolTip = description
      statusButton.setAccessibilityLabel(description)
      return
    }
    statusButton.effectiveAppearance.performAsCurrentDrawingAppearance {
      switch displayMode {
      case .full:
        statusButton.imagePosition = .imageLeft
        statusButton.image = StatusGaugeImage.make(
          remainingPercentage: remainingPercentage,
          isStale: isStale
        )
        statusButton.attributedTitle = makePercentageTitle(
          remainingPercentage: remainingPercentage,
          foregroundColor: .white
        )
      case .gaugeOnly:
        statusButton.imagePosition = .imageOnly
        statusButton.image = StatusGaugeImage.make(
          remainingPercentage: remainingPercentage,
          isStale: isStale
        )
        statusButton.attributedTitle = NSAttributedString(string: "")
      case .percentageOnly:
        statusButton.imagePosition = .noImage
        statusButton.image = nil
        statusButton.attributedTitle = makePercentageTitle(
          remainingPercentage: remainingPercentage,
          foregroundColor: .white
        )
      }
    }
    let period = windowDurationMins.map { UsageWindowPresentation(durationMinutes: $0).period + " " } ?? ""
    let usageDescription = "Codex \(period)잔여 사용률 \(percentageText)\(staleDescription)"
    statusButton.toolTip = usageDescription
    statusButton.setAccessibilityLabel(usageDescription)
  }

  private func providerStatusTitle(claude: String, codex: String) -> NSAttributedString {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
      .foregroundColor: NSColor.labelColor,
    ]
    let title = NSMutableAttributedString(string: "")
    func appendProvider(bundleID: String, resource: String?, fallback: String, value: String) {
      if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
        let image = resource.flatMap({ NSImage(contentsOf: app.appendingPathComponent("Contents/Resources/\($0)")) })
          ?? (resource == nil ? NSWorkspace.shared.icon(forFile: app.path) : nil)
      {
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: -2, width: 15, height: 15)
        title.append(NSAttributedString(attachment: attachment))
      } else {
        title.append(NSAttributedString(string: fallback, attributes: attributes))
      }
      title.append(NSAttributedString(string: " \(value)", attributes: attributes))
    }
    appendProvider(bundleID: "com.anthropic.claudefordesktop", resource: nil, fallback: "Claude", value: claude)
    title.append(NSAttributedString(string: "  ", attributes: attributes))
    appendProvider(bundleID: "com.openai.codex", resource: "icon-codex-light.png", fallback: "Codex", value: codex)
    return title
  }

  // 잔여율 숫자와 퍼센트 기호의 위계를 분리한 메뉴바 타이포 생성
  private func makePercentageTitle(
    remainingPercentage: Int?,
    foregroundColor: NSColor
  ) -> NSAttributedString {
    let textShadow = NSShadow()
    textShadow.shadowColor = NSColor.black.withAlphaComponent(0.72)
    textShadow.shadowBlurRadius = 1.5
    textShadow.shadowOffset = .zero

    guard let remainingPercentage else {
      return NSAttributedString(
        string: " —",
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
          .foregroundColor: foregroundColor,
          .shadow: textShadow,
        ]
      )
    }

    let percentageTitle = NSMutableAttributedString(
      string: " \(remainingPercentage)",
      attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
        .foregroundColor: foregroundColor,
        .kern: 0.1,
        .shadow: textShadow,
      ]
    )
    percentageTitle.append(
      NSAttributedString(
        string: "%",
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold),
          .foregroundColor: foregroundColor.withAlphaComponent(0.92),
          .baselineOffset: 1,
          .shadow: textShadow,
        ]
      )
    )
    return percentageTitle
  }

  // 잠자기·디스플레이·appearance 변경을 받아 상태 항목 갱신
  private func configureSystemObservers() {
    NSWorkspace.shared.notificationCenter.addObserver(
      self,
      selector: #selector(handleDidWake),
      name: NSWorkspace.didWakeNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleScreenParametersChanged),
      name: NSApplication.didChangeScreenParametersNotification,
      object: nil
    )
    appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in
        self?.redrawStatusItem()
      }
    }
  }

  // 메뉴바 클릭 시 사용량 상세 popover 표시 전환
  @objc private func handleStatusItemClick() {
    if let event = NSApp.currentEvent,
      event.type == .rightMouseUp || event.modifierFlags.contains(.control)
    {
      showStatusMenu()
    } else if usagePopover.isShown {
      usagePopover.performClose(nil)
    } else {
      showUsagePopover()
    }
  }

  private func showUsagePopover() {
    guard let statusButton = statusItem.button, !usagePopover.isShown else { return }
    if usageStore.shouldRefreshOnMenuOpen { usageStore.refreshUsage() }
    claudeMenu.refresh()
    refreshCats()
    NSApp.activate(ignoringOtherApps: true)
    usagePopover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
  }

  private func showStatusMenu() {
    let menu = NSMenu()
    var actions = [
      ("\(AppIdentity.displayName) 열기", #selector(revealPopover)),
      ("새로고침", #selector(refreshFromMenu)),
    ]
    if catStore.enabled {
      let title = catDesktop.wantsVisible ? "바탕화면 고양이 끄기" : "바탕화면 고양이 켜기"
      actions.append((title, #selector(toggleCatDesktop)))
    }
    actions.append(("개발자에게 피드백", #selector(openFeedbackMail)))
    actions.append(("종료", #selector(quitFromMenu)))
    for (title, action) in actions {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
      item.target = self
    }
    if let button = statusItem.button {
      menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
    }
  }

  @objc private func revealPopover() { showUsagePopover() }
  @objc private func refreshFromMenu() {
    usageStore.refreshUsage()
    refreshCats(force: true)
  }
  @objc private func toggleCatDesktop() { catDesktop.toggle() }
  @objc private func openFeedbackMail() { NSWorkspace.shared.open(feedbackEmailURL) }
  @objc private func quitFromMenu() { NSApp.terminate(nil) }

  private func updateCatAnimation() {
    guard catStore.enabled, catStore.state.display != .original else {
      catAnimationTimer?.invalidate()
      catAnimationTimer = nil
      catFrame = 0
      return
    }
    guard catAnimationTimer == nil else { return }
    catAnimationTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled {
          if self.catFrame == 0 { return }
          self.catFrame = 0
        } else {
          self.catFrame = (self.catFrame + 1) % 12
        }
        self.redrawStatusItem()
      }
    }
  }

  private func refreshCats(force: Bool = false) {
    guard catStore.enabled else { return }
    catStore.refresh(force: force)
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard catStore.enabled else { return }
    for url in urls where url.scheme == "harmon-usagebar" && url.host == "agent" {
      catDesktop.handleActivity(url)
    }
  }

  // 잠자기 복귀 후 마지막 값을 stale로 표시하고 즉시 갱신
  @objc private func handleDidWake() {
    usageStore.refreshAfterWake()
    claudeMenu.refresh()
    refreshCats(force: true)
  }

  // 디스플레이 재구성 후 메뉴바 항목 가시성 복구
  @objc private func handleScreenParametersChanged() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
      guard let self else {
        return
      }
      self.statusItem.isVisible = true
      self.redrawStatusItem()
      self.catDesktop.repositionAfterDisplayChange()
    }
  }

  // 현재 appearance에서 메뉴바 게이지 다시 렌더링
  private func redrawStatusItem() {
    updateStatusItem(
      remainingPercentage: usageStore.remainingPercentage,
      windowDurationMins: usageStore.windowDurationMins,
      isStale: usageStore.isStale,
      displayMode: usageStore.menuBarDisplayMode
    )
  }

  // 시스템 로그인 자동 실행 등록 상태 전환
  private func toggleLaunchAtLogin() {
    do {
      if SMAppService.mainApp.status == .enabled {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
    } catch {
      // 시스템 설정에서 승인이 필요한 경우 기존 상태를 유지
    }
    updateLaunchAtLoginState()
  }

  // 시스템 등록 상태와 승인 필요 여부를 상세 화면에 반영
  private func updateLaunchAtLoginState() {
    let launchStatus = SMAppService.mainApp.status
    usageStore.updateLaunchAtLoginState(
      enabled: launchStatus == .enabled,
      requiresApproval: launchStatus == .requiresApproval
    )
  }
}

@MainActor
private struct CatPopoverRoot: View {
  @ObservedObject var catStore: CatCollectionStore
  let usage: AnyView
  let onToggleDesktop: () -> Void
  let onOpenSetup: () -> Void

  var body: some View {
    if catStore.enabled {
      CatCollectionShell(
        store: catStore, usage: usage, onToggleDesktop: onToggleDesktop, onOpenSetup: onOpenSetup)
    } else {
      usage
    }
  }
}

@MainActor
private struct UsageBarSetupContent: View {
  @ObservedObject var usageStore: UsageStore
  @ObservedObject var claudeMenu: ClaudeUsageMenu
  @AppStorage(CodexCLI.executablePathPreferenceKey) private var codexExecutablePath = ""
  @AppStorage(claudeUsageEnabledPreferenceKey) private var claudeEnabled = false
  let onEnableClaude: () -> Void
  let onClose: () -> Void

  private var codexStatus: String {
    if usageStore.isRefreshing { return "확인 중" }
    switch usageStore.dataStatus {
    case .loading: return "연결 대기 중"
    case .unavailable: return usageStore.lastErrorMessage ?? "CLI 연결 확인 필요"
    case .live:
      guard let remaining = usageStore.remainingPercentage else { return "연결됨" }
      return "연결됨 · \(usageStore.windowPresentation.period) \(remaining)% 남음"
    case .stale: return usageStore.lastErrorMessage ?? "갱신 확인 필요"
    }
  }

  private func setCodexExecutablePath(_ path: String?) -> Bool {
    guard !usageStore.isRefreshing else { return false }
    if let path {
      guard let executable = CodexCLI.validatedExecutable(at: path) else { return false }
      codexExecutablePath = executable.path
    } else {
      codexExecutablePath = ""
    }
    usageStore.refreshUsage()
    return true
  }

  private var claudeStatus: String {
    guard claudeMenu.connectionState.isConnected || claudeMenu.snapshot != nil else { return "연결 전" }
    guard claudeEnabled else { return "메뉴바 표시 꺼짐" }
    let claudeCheck = claudeMenu.connectionCheck
    if claudeCheck == .awaitingCapture { return "새 사용량 수신 대기 중" }
    guard let snapshot = claudeMenu.snapshot?.active(at: .now),
      let window = snapshot.sevenDay ?? snapshot.fiveHour
    else { return "Claude 사용량을 기다리는 중" }
    let period = snapshot.sevenDay == nil ? "5시간" : "주간"
    let label = claudeCheck == .verified ? "수신 확인됨" : "저장된 기록"
    return "\(label) · \(period) \(window.remainingPercentage)% 남음"
  }

  private func copy(_ text: String) -> Bool {
    let clipboard = NSPasteboard.general
    clipboard.clearContents()
    return clipboard.setString(text, forType: .string)
  }

  var body: some View {
    UsageBarSetupView(
      codexStatus: codexStatus, codexExecutablePath: codexExecutablePath,
      isCodexRefreshing: usageStore.isRefreshing, isCodexConnected: usageStore.dataStatus == .live,
      claudeStatus: claudeStatus, claudeEnabled: claudeEnabled,
      claudeCheck: claudeMenu.connectionCheck, claudeLastReceivedAt: claudeMenu.lastReceivedAt,
      onSetCodexExecutablePath: setCodexExecutablePath,
      onRefreshCodex: { usageStore.refreshUsage() },
      claudeConnection: claudeMenu.connectionState, claudeConnectionError: claudeMenu.connectionError,
      onConnectClaude: {
        onEnableClaude()
        claudeMenu.connect()
      },
      onDisconnectClaude: claudeMenu.disconnect,
      onCheckClaude: claudeMenu.checkConnection,
      onEnableClaude: onEnableClaude,
      onCopyClaudeCommand: {
        guard let executable = Bundle.main.executableURL,
          let settings = try? ClaudeUsageSnapshot.statusLineSettings(executable: executable)
        else { return false }
        let copied = copy(settings)
        if copied { claudeMenu.resetConnectionCheck() }
        return copied
      },
      onCopySetupRequest: {
        guard let executable = Bundle.main.executableURL,
          let request = try? UsageBarSetupRequest.text(executable: executable)
        else { return false }
        let copied = copy(request)
        if copied { claudeMenu.resetConnectionCheck() }
        return copied
      },
      onClose: onClose
    )
  }
}

@main
enum UsageBarEntryPoint {
  @MainActor
  static func main() {
    if CommandLine.arguments.dropFirst().first == "--capture-claude-usage" {
      do {
        try ClaudeUsageSnapshot.captureStatusLine()
      } catch {
        FileHandle.standardError.write(Data("\(AppIdentity.displayName)에서 Claude 사용량을 저장하지 못했습니다.\n".utf8))
        exit(EXIT_FAILURE)
      }
      return
    }

    CodexUsageMenuBarApp.main()
  }
}

struct CodexUsageMenuBarApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  var body: some Scene {
    Settings {
      EmptyView()
    }
  }
}

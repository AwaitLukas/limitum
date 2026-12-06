import Foundation
import Testing
@testable import LimitumCore

@Test func aFailedRefreshKeepsTheLastReadingUntilItsWindowExpires() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let session = try #require(QuotaWindow(usedPercent: 27.5, resetsAt: now + 60, durationMinutes: 300))
    let weekly = try #require(QuotaWindow(usedPercent: 10, resetsAt: now + 3_600, durationMinutes: 10_080))
    let reading = QuotaReading(source: .codex, observedAt: now, windows: [weekly, session])
    var status = QuotaStatus()

    status.apply(.reading(reading))
    #expect(status.reading?.menuValue(at: now) == "72%")

    status.apply(.failed("Network unavailable"))
    #expect(status.message == "Network unavailable")
    #expect(status.reading?.menuValue(at: now + 59) == "72%")
    #expect(status.reading?.menuValue(at: now + 60) == "—")
    #expect(status.reading?.isCurrent(weekly, at: now + 60) == true)

    status.apply(.notConfigured("Signed out"))
    #expect(status.reading == nil)
}

@Test func quotasShowAnUnambiguousWeeklyFallbackAndHandlePercentageBoundaries() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let weekly = try #require(QuotaWindow(usedPercent: 99.9, resetsAt: now + 60, durationMinutes: 10_080))
    let reading = QuotaReading(source: .claudeCode, observedAt: now, windows: [weekly])

    #expect(reading.menuValue(at: now) == "<1% wk")
    #expect(QuotaWindow(usedPercent: 103, resetsAt: nil, durationMinutes: 300)?.displayRemaining == "0%")
    #expect(QuotaWindow(usedPercent: -1, resetsAt: nil, durationMinutes: 300) == nil)
    #expect(QuotaWindow(usedPercent: .nan, resetsAt: nil, durationMinutes: 300) == nil)
}

@Test func readingsWithoutAResetStopDisplayingAfterThirtyMinutes() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let session = try #require(QuotaWindow(usedPercent: 20, resetsAt: nil, durationMinutes: 300))
    let reading = QuotaReading(source: .claudeDesktop, observedAt: now, windows: [session])

    #expect(reading.nextDisplayChange(after: now) == now + 1_800)
    #expect(reading.nextDisplayChange(after: now + 1_800) == nil)
    #expect(reading.menuValue(at: now + 1_799) == "80%")
    #expect(reading.menuValue(at: now + 1_800) == "—")
}

@Test func aUsedUpLimitCountsDownToItsResetMinuteByMinute() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now + 2 * 3_600 + 13 * 60 + 30
    let session = try #require(QuotaWindow(usedPercent: 100, resetsAt: reset, durationMinutes: 300))
    let weekly = try #require(QuotaWindow(usedPercent: 40, resetsAt: now + 3 * 86_400, durationMinutes: 10_080))
    let reading = QuotaReading(source: .claudeCode, observedAt: now, windows: [session, weekly])

    #expect(reading.blockedUntil(at: now) == reset)
    #expect(reading.menuValue(at: now) == "↻ 2h 14m")
    #expect(reading.nextDisplayChange(after: now) == reset - 133 * 60)
    #expect(reading.menuValue(at: reset - 133 * 60) == "↻ 2h 13m")
    #expect(reading.menuValue(at: reset - 120 * 60) == "↻ 2h")
    #expect(reading.menuValue(at: reset - 61) == "↻ 2m")
    #expect(reading.menuValue(at: reset - 60) == "↻ 1m")
    #expect(reading.menuValue(at: reset - 1) == "↻ 1m")
    #expect(reading.nextDisplayChange(after: reset - 1) == reset)
    #expect(reading.menuValue(at: reset) == "—")
}

@Test func aUsedUpWeeklyLimitShowsItsResetDayUntilTheFinalDay() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now + 3 * 86_400
    let session = try #require(QuotaWindow(usedPercent: 36, resetsAt: now + 3_600, durationMinutes: 300))
    let weekly = try #require(QuotaWindow(usedPercent: 100, resetsAt: reset, durationMinutes: 10_080))
    let reading = QuotaReading(source: .codex, observedAt: now, windows: [session, weekly])

    #expect(reading.menuValue(at: now) == "↻ " + reset.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
    #expect(reading.nextDisplayChange(after: now + 3_600) == reset - 86_400)
    #expect(reading.menuValue(at: reset - 86_400) == "↻ 24h")
    #expect(reading.menuValue(at: reset - 86_340) == "↻ 23h 59m")

    let usedUpSession = try #require(QuotaWindow(usedPercent: 100, resetsAt: now + 3_600, durationMinutes: 300))
    let bothUsedUp = QuotaReading(source: .codex, observedAt: now, windows: [usedUpSession, weekly])
    #expect(bothUsedUp.blockedUntil(at: now) == reset)
}

@Test func aUsedUpLimitWithoutAResetTimeShowsZeroPercent() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let session = try #require(QuotaWindow(usedPercent: 36, resetsAt: nil, durationMinutes: 300))
    let weekly = try #require(QuotaWindow(usedPercent: 100, resetsAt: nil, durationMinutes: 10_080))
    let reading = QuotaReading(source: .claudeDesktop, observedAt: now, windows: [session, weekly])

    #expect(reading.blockedUntil(at: now) == nil)
    #expect(reading.menuValue(at: now) == "0%")
    #expect(reading.menuValue(at: now + 1_800) == "—")
}

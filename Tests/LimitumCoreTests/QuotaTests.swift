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

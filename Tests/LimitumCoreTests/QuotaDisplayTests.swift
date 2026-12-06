import Foundation
import Testing
@testable import LimitumCore

@Test func theMenuBarAndPopoverShowOnlyConfiguredProviders() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var claude = QuotaStatus()
    var codex = QuotaStatus()

    func display() -> QuotaDisplay { QuotaDisplay(claude: claude, codex: codex, at: now) }

    #expect(display().providers.isEmpty)
    #expect(display().menuTitle.isEmpty)

    let codexWindow = try #require(QuotaWindow(usedPercent: 21, resetsAt: now + 600, durationMinutes: 300))
    codex.apply(.reading(QuotaReading(source: .codex, observedAt: now, windows: [codexWindow])))
    claude.apply(.notConfigured("Signed out"))
    #expect(display().providers.map(\.name) == ["Codex"])
    #expect(display().menuTitle == "Codex 79%")
    #expect(display().accessibilityTitle == "Codex 79% remaining")

    let claudeWindow = try #require(QuotaWindow(usedPercent: 97, resetsAt: now + 600, durationMinutes: 300))
    claude.apply(.reading(QuotaReading(source: .claudeCode, observedAt: now, windows: [claudeWindow])))
    #expect(display().menuTitle == "Claude 3% · Codex 79%")

    codex.apply(.notConfigured("Signed out"))
    #expect(display().providers.map(\.name) == ["Claude"])
    #expect(display().menuTitle == "Claude 3%")
}

@Test func aConfiguredProviderStaysVisibleDuringARefreshFailure() {
    var claude = QuotaStatus()
    let codex = QuotaStatus()

    claude.apply(.failed("Temporary failure", configured: true))
    #expect(QuotaDisplay(claude: claude, codex: codex, at: .now).menuTitle == "Claude —")

    claude.apply(.unavailable("No current limit"))
    #expect(QuotaDisplay(claude: claude, codex: codex, at: .now).providers.map(\.name) == ["Claude"])

    claude.apply(.notConfigured("Signed out"))
    #expect(QuotaDisplay(claude: claude, codex: codex, at: .now).providers.isEmpty)
}

@Test func aUsedUpProviderAnnouncesWhenItsLimitResets() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let window = try #require(QuotaWindow(usedPercent: 100, resetsAt: now + 2 * 3_600 + 14 * 60, durationMinutes: 300))
    var claude = QuotaStatus()
    claude.apply(.reading(QuotaReading(source: .claudeCode, observedAt: now, windows: [window])))
    let display = QuotaDisplay(claude: claude, codex: QuotaStatus(), at: now)

    #expect(display.menuTitle == "Claude ↻ 2h 14m")
    #expect(display.accessibilityTitle.hasPrefix("Claude limit reached, resets "))
}

import AppKit
import Foundation
import LimitumCore
import Testing
@testable import Limitum

@MainActor
@Test func openingTheMenuRefreshesCachedReadingsAtMostOnceEveryThirtySeconds() async throws {
    let time = TestTime()
    let model = try time.makeModel()
    let launch = try #require(model.refresh())
    #expect(model.refreshOnOpen() == nil)
    #expect(model.refresh() == nil)
    await launch.value
    #expect(model.display.menuTitle == "Claude 75% · Codex 40%")

    time.advance(by: 29)
    #expect(model.refreshOnOpen() == nil)
    time.advance(by: 1)
    let opened = try #require(model.refreshOnOpen())
    #expect(model.display.menuTitle == "Claude 75% · Codex 40%")
    #expect(model.refreshOnOpen() == nil)
    await opened.value
    #expect(!model.isRefreshing)

    time.advance(by: 299)
    #expect(model.updateIfDue() == nil)
    time.advance(by: 1)
    let scheduled = try #require(model.updateIfDue())
    await scheduled.value
}

@MainActor
@Test func automaticRefreshFollowsTheCurrentPowerSource() async throws {
    let time = TestTime()
    let model = try time.makeModel()
    #expect(model.setExternalPower(true) == nil)
    let launch = try #require(model.refresh())
    await launch.value

    time.advance(by: 119)
    #expect(model.updateIfDue() == nil)
    time.advance(by: 1)
    let pluggedIn = try #require(model.updateIfDue())
    await pluggedIn.value

    time.advance(by: 119)
    #expect(model.setExternalPower(false) == nil)
    time.advance(by: 180)
    #expect(model.updateIfDue() == nil)
    time.advance(by: 1)
    let onBattery = try #require(model.updateIfDue())
    await onBattery.value

    time.advance(by: 130)
    let pluggedBackIn = try #require(model.setExternalPower(true))
    await pluggedBackIn.value
    #expect(model.updateIfDue() == nil)
}

@MainActor
@Test func expirationChangesTheMenuBarWithoutStartingAProviderRefresh() async throws {
    let time = TestTime()
    let model = try time.makeModel(claudeExpiresAfter: 60)
    let launch = try #require(model.refresh())
    await launch.value

    time.advance(by: 59)
    #expect(model.updateIfDue() == nil)
    #expect(model.display.menuTitle == "Claude 75% · Codex 40%")
    time.advance(by: 1)
    #expect(model.updateIfDue() == nil)
    #expect(model.display.menuTitle == "Claude — · Codex 40%")
}

@MainActor
@Test func aUsedUpLimitCountsDownInTheMenuBarWithoutRefreshingProviders() async throws {
    let time = TestTime()
    let model = try time.makeModel(claudeExpiresAfter: 2 * 3_600 + 14 * 60, claudeUsedPercent: 100)
    let launch = try #require(model.refresh())
    await launch.value
    #expect(model.display.menuTitle == "Claude ↻ 2h 14m · Codex 40%")

    time.advance(by: 60)
    #expect(model.updateIfDue() == nil)
    #expect(model.display.menuTitle == "Claude ↻ 2h 13m · Codex 40%")
}

@MainActor
private final class TestTime {
    private var instant = ContinuousClock.now
    private var date = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(by seconds: Int) {
        instant += .seconds(seconds)
        date += TimeInterval(seconds)
    }

    func makeModel(
        claudeExpiresAfter: TimeInterval = 3_600, claudeUsedPercent: Double = 25, hasCodex: Bool = true
    ) throws -> UsageModel {
        let claudeWindow = try #require(QuotaWindow(
            usedPercent: claudeUsedPercent, resetsAt: date + claudeExpiresAfter, durationMinutes: 300
        ))
        let codexWindow = try #require(QuotaWindow(usedPercent: 60, resetsAt: date + 3_600, durationMinutes: 300))
        let claude = QuotaReading(source: .claudeCode, observedAt: date, windows: [claudeWindow])
        let codex = QuotaReading(source: .codex, observedAt: date, windows: [codexWindow])
        return UsageModel(
            clockNow: { self.instant }, wallNow: { self.date },
            readClaude: { .reading(claude) },
            readCodex: { hasCodex ? .reading(codex) : .notConfigured("Install Codex") }
        )
    }
}

@MainActor
@Test(arguments: [false, true])
func nativeMenuShowsConfiguredQuotasAndUpdatesOnOpen(hasCodex: Bool) async throws {
    let time = TestTime()
    let model = try time.makeModel(claudeExpiresAfter: 60, hasCodex: hasCodex)
    let launch = try #require(model.refresh())
    await launch.value
    let menu = QuotaMenu(model: model)
    menu.menuNeedsUpdate(menu)

    let codexRows = hasCodex ? ["Codex", "5-hour limit · 40% left"] : []
    #expect(menu.items.filter(\.isSectionHeader).map(\.title) == (hasCodex ? ["Claude", "Codex"] : ["Claude"]))
    #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        == ["Claude", "5-hour limit · 75% left"] + codexRows + ["Refresh Now", "Quit Limitum"])
    let limit = try #require(menu.item(withTitle: "5-hour limit · 75% left"))
    let labels = try #require(limit.view as? NSStackView).arrangedSubviews.compactMap { $0 as? NSTextField }
    #expect(labels.first?.stringValue == limit.title)
    #expect(labels.first?.textColor == .labelColor)
    #expect(labels.last?.stringValue.hasPrefix("Resets ") == true)
    #expect(labels.last?.textColor == .secondaryLabelColor)
    #expect(limit.action == nil)
    #expect(!limit.isEnabled)
    #expect(menu.item(withTitle: "Refresh Now")?.subtitle == "Automatically every 5 min")
    #expect(menu.item(withTitle: "Quit Limitum")?.keyEquivalent == "q")

    time.advance(by: 60)
    menu.menuWillOpen(menu)
    menu.updateWhileOpen()
    #expect(model.isRefreshing)
    #expect(menu.item(withTitle: "5-hour limit · Expired") != nil)
    let refresh = try #require(menu.item(withTitle: "Refresh Now"))
    #expect(!refresh.isEnabled)
    #expect(refresh.subtitle == "Refreshing usage…")
    menu.menuDidClose(menu)
}

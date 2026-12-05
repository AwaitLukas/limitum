import Foundation
import LimitumCore
import Observation

@MainActor
@Observable
final class UsageModel {
    private enum Provider { case claude, codex }

    private(set) var claude = QuotaStatus()
    private(set) var codex = QuotaStatus()
    private(set) var now = Date()
    private(set) var isRefreshing = false
    private var usesExternalPower = false
    @ObservationIgnored private var lastAttempt: ContinuousClock.Instant?
    @ObservationIgnored private var scheduledUpdate: Task<Void, Never>?
    private let clockNow: () -> ContinuousClock.Instant
    private let wallNow: () -> Date
    private let readClaude: @Sendable () -> QuotaResult
    private let readCodex: @Sendable () -> QuotaResult

    var display: QuotaDisplay { QuotaDisplay(claude: claude, codex: codex, at: now) }
    var refreshIntervalMinutes: Int { usesExternalPower ? 2 : 5 }

    init(
        clockNow: @escaping () -> ContinuousClock.Instant = { .now },
        wallNow: @escaping () -> Date = { .now },
        readClaude: @escaping @Sendable () -> QuotaResult = { ClaudeUsage().read() },
        readCodex: @escaping @Sendable () -> QuotaResult = { CodexUsage().read() }
    ) {
        self.clockNow = clockNow
        self.wallNow = wallNow
        self.readClaude = readClaude
        self.readCodex = readCodex
        now = wallNow()
    }

    deinit {
        scheduledUpdate?.cancel()
    }

    @discardableResult
    func setExternalPower(_ external: Bool) -> Task<Void, Never>? {
        guard usesExternalPower != external else { return nil }
        usesExternalPower = external
        guard lastAttempt != nil else { return nil }
        return updateIfDue()
    }

    @discardableResult
    func refreshOnOpen() -> Task<Void, Never>? {
        if let lastAttempt, clockNow() < lastAttempt + .seconds(30) {
            scheduleUpdate()
            return nil
        }
        return refresh()
    }

    @discardableResult
    func updateIfDue() -> Task<Void, Never>? {
        if let deadline = nextRefresh, clockNow() >= deadline {
            return refresh()
        }
        scheduleUpdate()
        return nil
    }

    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard !isRefreshing else { return nil }
        lastAttempt = clockNow()
        isRefreshing = true
        scheduleUpdate()

        return Task(priority: .utility) {
            await withTaskGroup(of: (Provider, QuotaResult).self) { group in
                group.addTask { [readClaude] in (.claude, readClaude()) }
                group.addTask { [readCodex] in (.codex, readCodex()) }
                for await (provider, result) in group {
                    switch provider {
                    case .claude: claude.apply(result)
                    case .codex: codex.apply(result)
                    }
                    scheduleUpdate()
                }
            }
            isRefreshing = false
            scheduleUpdate()
        }
    }

    private var nextRefresh: ContinuousClock.Instant? {
        guard !isRefreshing, let lastAttempt else { return nil }
        return lastAttempt + .seconds(refreshIntervalMinutes * 60)
    }

    private func scheduleUpdate() {
        scheduledUpdate?.cancel()
        scheduledUpdate = nil
        now = wallNow()

        var delays: [Duration] = []
        if let nextRefresh { delays.append(clockNow().duration(to: nextRefresh)) }
        for reading in [claude.reading, codex.reading].compactMap({ $0 }) {
            if let change = reading.nextDisplayChange(after: now) {
                delays.append(.seconds(change.timeIntervalSince(now)))
            }
        }
        guard let delay = delays.min() else { return }
        scheduledUpdate = Task { [weak self] in
            do {
                try await Task.sleep(for: max(.zero, delay), tolerance: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.updateIfDue()
        }
    }
}

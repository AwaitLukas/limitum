import Foundation
import Testing
@testable import LimitumCore

@Test func statusLineWritesQuotaWithoutPersistingOtherSessionFields() throws {
    let home = try TemporaryHome()
    let usage = ClaudeUsage(home: home.url, executable: nil)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let payload = Data("""
        {
          "session_id": "private-session", "transcript_path": "/private/secret-project",
          "rate_limits": {
            "five_hour": {"used_percentage": 28, "resets_at": 1800003600},
            "seven_day": {"used_percentage": 50, "resets_at": 1800007200}
          }
        }
        """.utf8)

    #expect(try usage.captureStatusLine(payload, at: now))
    #expect(try !usage.captureStatusLine(Data("{}".utf8), at: now + 30))

    guard case .reading(let reading) = usage.read(at: now + 60) else {
        Issue.record("Expected a usable Claude Code reading")
        return
    }
    #expect(reading.source == .claudeCode)
    #expect(reading.observedAt == now)
    #expect(reading.menuValue(at: now) == "72%")
    #expect(reading.windows.map(\.resetsAt) == [now + 3_600, now + 7_200])
    let saved = try String(contentsOf: home.support.appending(path: "Limitum/claude-quota.json"), encoding: .utf8)
    #expect(!saved.contains("private-session"))
    #expect(!saved.contains("secret-project"))
}

@Test func newerDesktopUsageTakesOverWithoutInventingAResetOrMixingScopes() throws {
    let home = try TemporaryHome()
    let usage = ClaudeUsage(home: home.url, executable: nil)
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let payload = Data("""
        {
          "rate_limits": {
            "five_hour": {"used_percentage": 10, "resets_at": 1800003600},
            "seven_day": {"used_percentage": 50, "resets_at": 1800007200}
          }
        }
        """.utf8)
    try usage.captureStatusLine(payload, at: now)
    try home.writeDesktopHistory("""
        {
          "version": 2,
          "samples": [
            {"t": 1800000020000, "org": "second", "u": {"fh": 42}},
            {"t": 1800000010000, "org": "first", "u": {"fh": 17, "sd": 59}}
          ]
        }
        """)

    guard case .reading(let reading) = usage.read(at: now + 30) else {
        Issue.record("Expected an available Desktop reading")
        return
    }
    #expect(reading.source == .claudeDesktop)
    #expect(reading.observedAt == now + 20)
    #expect(reading.menuValue(at: now + 30) == "58%")
    #expect(reading.windows.count == 1)
    #expect(reading.windows.first?.resetsAt == nil)

    guard case .reading(let later) = usage.read(at: now + 1_820) else {
        Issue.record("Expected the latest Desktop reading to be retained for its timestamp")
        return
    }
    #expect(later.source == .claudeDesktop)
    #expect(later.menuValue(at: now + 1_820) == "—")
}

@Test func desktopUsesTheLatestObservationEvenWhenItsWindowsAreMissing() throws {
    let home = try TemporaryHome()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    try home.writeDesktopHistory("""
        {
          "version": 2,
          "samples": [
            {"t": 1800000000000, "org": "first", "u": {"fh": 17}},
            {"t": 1800000010000, "org": "second", "u": {}}
          ]
        }
        """)
    guard case .notConfigured = ClaudeUsage(home: home.url, executable: nil).read(at: now + 15) else {
        Issue.record("The previous organization’s quota must not be shown")
        return
    }
}

final class TemporaryHome {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    var support: URL { url.appending(path: "Library/Application Support", directoryHint: .isDirectory) }

    func writeDesktopHistory(_ contents: String) throws {
        let directory = support.appending(path: "Claude", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: directory.appending(path: "plan-usage-history.json"))
    }
}

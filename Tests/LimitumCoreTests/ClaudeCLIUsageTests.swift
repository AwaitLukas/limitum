import Foundation
import Testing
@testable import LimitumCore

@Test func claudeCLIReadsCurrentQuotaWithoutAStatusLineOrPrompt() throws {
    let home = try TemporaryHome()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let executable = try claudeFixture(in: home.url, reply: """
        {"type":"control_response","response":{"request_id":"limitum-usage","subtype":"success","response":{
          "subscription_type":"pro","rate_limits_available":true,"rate_limits":{
            "five_hour":{"utilization":97,"resets_at":"2027-01-15T09:00:00.000+00:00"},
            "seven_day":{"utilization":25,"resets_at":1800007200}
          }
        }}}
        """)
    guard case .reading(let reading) = ClaudeUsage(home: home.url, executable: executable).read(at: now) else {
        Issue.record("Expected live Claude limits without a status-line snapshot")
        return
    }
    #expect(reading.source == .claudeCode)
    #expect(reading.menuValue(at: now) == "3%")
    #expect(reading.windows.map(\.remainingPercent) == [3, 75])
    #expect(reading.windows.first?.resetsAt == now + 3_600)
}

@Test func claudeCLISupportsGroupedLimitsWithoutPickingAModelSpecificAllowance() throws {
    let home = try TemporaryHome()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let executable = try claudeFixture(in: home.url, reply: """
        {"type":"control_response","response":{"request_id":"limitum-usage","subtype":"success","response":{
          "subscription_type":"max","rate_limits_available":true,"rate_limits":{"limits":[
            {"kind":"session","percent":97,"resets_at":1800003600},
            {"kind":"weekly_scoped","percent":99,"resets_at":1800007200},
            {"kind":"weekly","percent":25,"resets_at":1800007200}
          ]}
        }}}
        """)
    guard case .reading(let reading) = ClaudeUsage(home: home.url, executable: executable).read(at: now) else {
        Issue.record("Expected plan-wide session and weekly limits")
        return
    }
    #expect(reading.windows.map(\.remainingPercent) == [3, 75])
}

@Test func claudeCLIWithoutASubscriptionIsHiddenAndAllowsTheDesktopFallback() throws {
    let home = try TemporaryHome()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let executable = try claudeFixture(in: home.url, reply: """
        {"type":"control_response","response":{"request_id":"limitum-usage","subtype":"success","response":{
          "subscription_type":null,"rate_limits_available":false,"rate_limits":null
        }}}
        """)
    let usage = ClaudeUsage(home: home.url, executable: executable)

    guard case .notConfigured = usage.read(at: now) else {
        Issue.record("An unsigned CLI by itself is not a configured provider")
        return
    }

    try home.writeDesktopHistory("""
        {"version":2,"samples":[{"t":1800000000000,"org":"fixture","u":{"fh":97,"sd":25}}]}
        """)
    guard case .reading(let reading) = usage.read(at: now) else {
        Issue.record("Expected the Desktop fallback")
        return
    }
    #expect(reading.source == .claudeDesktop)
    #expect(reading.menuValue(at: now) == "3%")
}

private func claudeFixture(in directory: URL, reply: String) throws -> URL {
    let executable = directory.appending(path: "claude-fixture")
    let decoded = try JSONSerialization.jsonObject(with: Data(reply.utf8))
    let wire = String(decoding: try JSONSerialization.data(withJSONObject: decoded), as: UTF8.self)
    let script = """
        #!/bin/sh
        IFS= read -r message || exit 10
        case "$message" in
            *'"subtype":"get_usage"'*) ;;
            *) exit 11 ;;
        esac
        case "$message" in
            *'"skip_behaviors":true'*) ;;
            *) exit 12 ;;
        esac
        if IFS= read -r extra; then exit 13; fi
        cat <<'LIMITUM_RESPONSE'
        {"type":"system","subtype":"init"}
        \(wire)
        LIMITUM_RESPONSE
        """
    try Data((script + "\n").utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    return executable
}

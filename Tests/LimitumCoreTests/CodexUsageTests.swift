import Foundation
import Testing
@testable import LimitumCore

@Test func codexReadsTheCodexBucketThroughTheAppServerHandshake() throws {
    let home = try TemporaryHome()
    let executable = try makeServer(in: home.url, script: """
        \(handshake)
        printf '%s\\n' '{"method":"account/rateLimits/updated","params":{}}'
        printf '%s\\n' '{"id":2,"result":{"account":{"type":"chatgpt"}}}'
        expect account/rateLimits/read
        printf '%s\\n' '{"id":3,"result":{"rateLimits":{"limitId":"different","primary":{"usedPercent":2,"windowDurationMins":300}},"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":27,"windowDurationMins":300,"resetsAt":4102444800},"secondary":{"usedPercent":63,"windowDurationMins":10080,"resetsAt":4102444800}}}}}'
        """)

    guard case .reading(let reading) = CodexUsage(executable: executable).read() else {
        Issue.record("Expected a subscription reading from the fixture app server")
        return
    }
    #expect(reading.source == .codex)
    #expect(reading.menuValue(at: .now) == "73%")
    #expect(reading.windows.map(\.remainingPercent) == [73, 37])
    #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 4_102_444_800))
}

@Test func codexRejectsAnAPIKeyAccount() throws {
    let home = try TemporaryHome()
    let executable = try makeServer(in: home.url, script: """
        \(handshake)
        printf '%s\\n' '{"id":2,"result":{"account":{"type":"apiKey"}}}'
        """)
    guard case .notConfigured(let message) = CodexUsage(executable: executable).read() else {
        Issue.record("Expected the app to require a ChatGPT login")
        return
    }
    #expect(message.contains("ChatGPT"))
}

@Test func anUnresponsiveCodexProcessCannotBlockTheRefresh() throws {
    let home = try TemporaryHome()
    let executable = try makeServer(in: home.url, script: "exec /bin/sleep 10")
    let start = ContinuousClock.now
    guard case .failed = CodexUsage(executable: executable, timeout: .milliseconds(150)).read() else {
        Issue.record("Expected the fixture process to time out")
        return
    }
    #expect(start.duration(to: .now) < .seconds(5))
}

private let handshake = """
    expect() {
        IFS= read -r message || exit 10
        case "$message" in *"\\"$1\\""*) ;; *) exit 11 ;; esac
    }
    expect initialize
    printf '%s\\n' '{"id":1,"result":{"userAgent":"fixture"}}'
    expect initialized
    expect account/read
    """

private func makeServer(in directory: URL, script: String) throws -> URL {
    let executable = directory.appending(path: "codex-fixture")
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    return executable
}

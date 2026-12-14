import Foundation
import XCTest
@testable import OverwatchrCore

final class AgentRouteUsageTests: XCTestCase {
    private let sample = """
    {
      "accounts": [
        {"default": true, "detail": "subscription 73% used / 27% remaining", "limit": "subscription",
         "name": "default", "provider": "gpt", "resets_at": 1797776634, "status": "healthy", "used_percent": 73.0},
        {"default": false, "detail": "rate_limit_reached", "limit": "subscription",
         "name": "markster", "provider": "gpt", "resets_at": 1799617766, "status": "exhausted", "used_percent": 100.0},
        {"default": false, "detail": "", "limit": "subscription",
         "name": "central", "provider": "gpt", "resets_at": null, "status": "signed out", "used_percent": null},
        {"default": true, "detail": "", "limit": "5h session", "name": "default", "provider": "claude",
         "resets_at": "2026-12-14T16:39:59.947606+00:00", "status": "live", "used_percent": 0.0},
        {"default": true, "detail": "", "limit": "weekly (all models)", "name": "default", "provider": "claude",
         "resets_at": "2026-12-15T08:59:59+00:00", "status": "live", "used_percent": 78.0},
        {"default": false, "detail": "Claude Code access token is expired", "limit": "5h session",
         "name": "second", "provider": "claude", "resets_at": 1797212400, "status": "recorded", "used_percent": 1.0},
        {"default": false, "detail": "Claude Code access token is expired", "limit": "—",
         "name": "second", "provider": "claude", "resets_at": null, "status": "recorded", "used_percent": 10.0}
      ]
    }
    """

    func testGroupsWindowsByAccountAndProvider() throws {
        let snapshot = try AgentRouteUsageParser.parse(Data(sample.utf8))
        XCTAssertEqual(snapshot.providers.map(\.displayName), ["GPT", "Claude"])
        XCTAssertEqual(snapshot.providers[0].accounts.map(\.name), ["default", "central", "markster"])

        let claude = try XCTUnwrap(snapshot.providers.last?.activeAccount)
        XCTAssertEqual(claude.windows.map(\.label), ["5h session", "Weekly (all models)"])
        XCTAssertEqual(claude.peakPercent, 78)
        XCTAssertEqual(claude.level, .elevated)
        let expectedReset = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-14T16:39:59Z")).timeIntervalSince1970 + 0.947606
        XCTAssertEqual(try XCTUnwrap(claude.windows.first?.resetsAt).timeIntervalSince1970, expectedReset, accuracy: 0.001)
        XCTAssertEqual(snapshot.providers[0].activeAccount?.windows.first?.resetsAt, Date(timeIntervalSince1970: 1797776634))
        XCTAssertEqual(snapshot.providers.last?.accounts.last?.windows.last?.label, "Usage")
        XCTAssertEqual(claude.windows.first?.usedPercent, 0)
        XCTAssertEqual(snapshot.providers.last?.accounts.last?.windows.first?.usedPercent, 1)
    }

    func testStatesAndNotesExplainAccountsThatNeedAttention() throws {
        let accounts = try AgentRouteUsageParser.parse(Data(sample.utf8)).accounts
        let byID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

        XCTAssertEqual(byID["gpt/default"]?.state, .live)
        XCTAssertNil(byID["gpt/default"]?.note)
        XCTAssertEqual(byID["gpt/markster"]?.state, .exhausted)
        XCTAssertEqual(byID["gpt/markster"]?.level, .critical)
        XCTAssertEqual(byID["gpt/markster"]?.note, "Limit reached")
        XCTAssertEqual(byID["gpt/central"]?.state, .unavailable)
        XCTAssertNil(byID["gpt/central"]?.peakPercent)
        XCTAssertEqual(byID["gpt/central"]?.note, "Signed out")
        XCTAssertEqual(byID["claude/second"]?.state, .stale)
        XCTAssertEqual(byID["claude/second"]?.note, "Claude Code access token is expired")
    }

    func testMenuBarSummaryUsesEachProvidersActiveAccount() throws {
        let items = try AgentRouteUsageParser.parse(Data(sample.utf8)).summaryItems
        XCTAssertEqual(items, [
            AgentRouteUsageSummaryItem(label: "GPT", percent: 73, level: .normal, account: "default"),
            AgentRouteUsageSummaryItem(label: "Claude", percent: 78, level: .elevated, account: "default"),
        ])
    }

    func testRejectsUnexpectedOutput() {
        XCTAssertThrowsError(try AgentRouteUsageParser.parse(Data("Traceback (most recent call last)".utf8)))
        XCTAssertThrowsError(try AgentRouteUsageParser.parse(Data("{\"rows\": []}".utf8)))
    }

    func testLevelsAndFormatting() {
        XCTAssertEqual(AgentRouteUsageLevel(percent: 74.9), .normal)
        XCTAssertEqual(AgentRouteUsageLevel(percent: 75), .elevated)
        XCTAssertEqual(AgentRouteUsageLevel(percent: 95), .critical)
        XCTAssertEqual(AgentRouteUsageFormatter.percent(72.6), "73%")
        XCTAssertEqual(AgentRouteUsageFormatter.percent(nil), "—")

        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(AgentRouteUsageFormatter.timeUntil(now.addingTimeInterval(44 * 60 + 5), now: now), "45m")
        XCTAssertEqual(AgentRouteUsageFormatter.timeUntil(now.addingTimeInterval(3 * 3600 + 12 * 60), now: now), "3h 12m")
        XCTAssertEqual(AgentRouteUsageFormatter.timeUntil(now.addingTimeInterval(52 * 3600), now: now), "2d 4h")
        XCTAssertNil(AgentRouteUsageFormatter.timeUntil(now.addingTimeInterval(-60), now: now))
    }

    func testLocatesAgentRouteOutsideTheAppPath() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bin = home.appendingPathComponent(".agentroute/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let script = bin.appendingPathComponent("agentroute")
        try "#!/bin/sh\ncat <<'EOF'\n\(sample)\nEOF\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let client = try XCTUnwrap(AgentRouteUsageClient.locate(environment: ["HOME": home.path, "PATH": "/usr/bin:/bin"]))
        XCTAssertEqual(client.executable.path, script.path)
        XCTAssertEqual(try client.fetch().accounts.count, 5)
        XCTAssertNil(AgentRouteUsageClient.locate(environment: ["HOME": "/nonexistent", "PATH": ""]))
    }

    func testFetchTimesOut() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("agentroute")
        try "#!/bin/sh\nexec sleep 5\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        XCTAssertThrowsError(try AgentRouteUsageClient(executable: script).fetch(timeout: 0.3)) { error in
            XCTAssertEqual(error as? AgentRouteUsageClientError, .timedOut)
        }
    }
}

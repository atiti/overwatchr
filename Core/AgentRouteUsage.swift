import Foundation

/// How full a quota window is, used for colours and the menu bar summary.
public enum AgentRouteUsageLevel: Int, Comparable, Sendable {
    case normal, elevated, critical

    public init(percent: Double?) {
        guard let percent else {
            self = .normal
            return
        }
        switch percent {
        case 90...: self = .critical
        case 75...: self = .elevated
        default: self = .normal
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// AgentRoute's status words collapsed into the few states the UI needs.
public enum AgentRouteAccountState: Equatable, Sendable {
    /// Read live just now.
    case live
    /// Last recorded values; the live read failed or was skipped.
    case stale
    case exhausted
    case unavailable

    public init(status: String) {
        switch status.lowercased() {
        case "healthy", "live", "ok", "available", "warning": self = .live
        case "exhausted", "budget_reached", "rate_limited": self = .exhausted
        case "recorded", "not probed", "cached": self = .stale
        default: self = .unavailable
        }
    }
}

public struct AgentRouteUsageWindow: Equatable, Sendable {
    public let label: String
    public let usedPercent: Double?
    public let resetsAt: Date?

    public init(label: String, usedPercent: Double?, resetsAt: Date?) {
        self.label = label
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    public var level: AgentRouteUsageLevel { AgentRouteUsageLevel(percent: usedPercent) }
}

public struct AgentRouteAccountUsage: Identifiable, Equatable, Sendable {
    public let provider: String
    public let name: String
    public let isDefault: Bool
    public let status: String
    public let detail: String
    public let windows: [AgentRouteUsageWindow]

    public init(provider: String, name: String, isDefault: Bool, status: String, detail: String, windows: [AgentRouteUsageWindow]) {
        self.provider = provider
        self.name = name
        self.isDefault = isDefault
        self.status = status
        self.detail = detail
        self.windows = windows
    }

    public var id: String { "\(provider)/\(name)" }
    public var state: AgentRouteAccountState { AgentRouteAccountState(status: status) }

    /// The window closest to its limit; this is the one that stops work first.
    public var bindingWindow: AgentRouteUsageWindow? {
        windows.filter { $0.usedPercent != nil }.max { ($0.usedPercent ?? 0) < ($1.usedPercent ?? 0) }
    }

    public var peakPercent: Double? {
        return bindingWindow?.usedPercent
    }

    public var level: AgentRouteUsageLevel {
        state == .exhausted ? .critical : AgentRouteUsageLevel(percent: peakPercent)
    }

    /// A short human note, shown only when something needs attention.
    public var note: String? {
        switch state {
        case .live:
            return nil
        case .exhausted:
            return "Routing limit reached"
        case .stale, .unavailable:
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return state == .stale ? "Showing last recorded usage" : AgentRouteUsageParser.windowLabel(status)
        }
    }
}

public struct AgentRouteProviderUsage: Identifiable, Equatable, Sendable {
    public let provider: String
    public let accounts: [AgentRouteAccountUsage]

    public var id: String { provider }
    public var displayName: String { AgentRouteUsageSnapshot.displayName(forProvider: provider) }
    public var activeAccount: AgentRouteAccountUsage? { accounts.first(where: \.isDefault) ?? accounts.first }
}

/// One compact entry for the menu bar: the active account of one provider.
public struct AgentRouteUsageSummaryItem: Equatable, Sendable {
    public let label: String
    public let percent: Double?
    public let level: AgentRouteUsageLevel
    public let account: String
}

public struct AgentRouteUsageSnapshot: Equatable, Sendable {
    public let accounts: [AgentRouteAccountUsage]
    public let fetchedAt: Date
    public let supplementalWarning: String?

    public init(accounts: [AgentRouteAccountUsage], fetchedAt: Date, supplementalWarning: String? = nil) {
        self.accounts = accounts
        self.fetchedAt = fetchedAt
        self.supplementalWarning = supplementalWarning
    }

    public var providers: [AgentRouteProviderUsage] {
        let grouped = Dictionary(grouping: accounts, by: \.provider)
        return grouped.keys.sorted(by: Self.providerOrder).map { provider in
            let accounts = grouped[provider, default: []].sorted {
                if $0.isDefault != $1.isDefault { return $0.isDefault }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return AgentRouteProviderUsage(provider: provider, accounts: accounts)
        }
    }

    public var summaryItems: [AgentRouteUsageSummaryItem] {
        providers.compactMap { provider in
            guard let account = provider.activeAccount else { return nil }
            return AgentRouteUsageSummaryItem(
                label: provider.displayName,
                percent: account.peakPercent,
                level: account.level,
                account: account.name
            )
        }
    }

    public static func displayName(forProvider provider: String) -> String {
        switch provider.lowercased() {
        case "gpt", "openai", "codex": return "GPT"
        case "claude", "anthropic": return "Claude"
        case "grok", "xai": return "Grok"
        case "gemini": return "Gemini"
        default: return provider.capitalized
        }
    }

    private static func providerOrder(_ lhs: String, _ rhs: String) -> Bool {
        let known = ["gpt", "claude", "gemini", "grok"]
        let left = known.firstIndex(of: lhs) ?? known.count
        let right = known.firstIndex(of: rhs) ?? known.count
        return left == right ? lhs < rhs : left < right
    }
}

public enum AgentRouteUsageParserError: Error, LocalizedError, Equatable {
    case malformed

    public var errorDescription: String? {
        "AgentRoute returned usage data Overwatchr could not read."
    }
}

/// Reads `agentroute account list --json`: one row per account and quota window.
public enum AgentRouteUsageParser {
    public static func parse(_ data: Data, fetchedAt: Date = Date()) throws -> AgentRouteUsageSnapshot {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["accounts"] as? [[String: Any]] else {
            throw AgentRouteUsageParserError.malformed
        }

        var order: [String] = []
        var accounts: [String: AgentRouteAccountUsage] = [:]
        for row in rows {
            guard let provider = row["provider"] as? String, let name = row["name"] as? String else { continue }
            let key = "\(provider)/\(name)"
            let window = AgentRouteUsageWindow(
                label: windowLabel(row["limit"] as? String),
                usedPercent: number(row["used_percent"]),
                resetsAt: date(row["resets_at"])
            )
            let status = row["status"] as? String ?? "unknown"
            let detail = row["detail"] as? String ?? ""
            if let existing = accounts[key] {
                // Keep the least healthy status reported for any of the account's windows.
                let worse = rank(AgentRouteAccountState(status: status)) > rank(existing.state)
                accounts[key] = AgentRouteAccountUsage(
                    provider: provider, name: name,
                    isDefault: existing.isDefault || (row["default"] as? Bool ?? false),
                    status: worse ? status : existing.status,
                    detail: worse || existing.detail.isEmpty ? detail : existing.detail,
                    windows: existing.windows + [window]
                )
            } else {
                order.append(key)
                accounts[key] = AgentRouteAccountUsage(
                    provider: provider, name: name, isDefault: row["default"] as? Bool ?? false,
                    status: status, detail: detail, windows: [window]
                )
            }
        }
        return AgentRouteUsageSnapshot(accounts: order.compactMap { accounts[$0] }, fetchedAt: fetchedAt)
    }

    /// Capacity includes API and local backends too. Only the explicitly
    /// subscription-backed Grok backend belongs in this overview. GPT and
    /// Claude retain their per-account windows from the account list.
    public static func addingSubscriptionCapacity(_ data: Data, to snapshot: AgentRouteUsageSnapshot) throws -> AgentRouteUsageSnapshot {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["backends"] as? [[String: Any]] else {
            throw AgentRouteUsageParserError.malformed
        }
        guard !snapshot.accounts.contains(where: { $0.provider.lowercased() == "grok" }),
              let row = rows.first(where: { ($0["name"] as? String)?.lowercased() == "grok" }) else {
            return snapshot
        }
        let detail = row["detail"] as? String ?? ""
        let status = row["observed_status"] as? String ?? row["status"] as? String ?? "unknown"
        let percent = number(row["used_percent"])
        let available = row["ready"] as? Bool ?? true
        let account = AgentRouteAccountUsage(
            provider: "grok", name: "default", isDefault: true,
            status: !available || percent == nil ? "unavailable" : status,
            detail: !available ? (row["readiness_detail"] as? String ?? "Unavailable") :
                (percent == nil && detail.isEmpty ? "Usage unavailable" : detail),
            windows: [AgentRouteUsageWindow(label: "Subscription", usedPercent: percent, resetsAt: date(row["resets_at"]))]
        )
        return AgentRouteUsageSnapshot(accounts: snapshot.accounts + [account], fetchedAt: snapshot.fetchedAt)
    }

    /// A disabled capacity guard can omit usage even when the Grok subscription
    /// bridge is active. Only accept an explicitly configured loopback endpoint.
    public static func grokBridgeURL(_ data: Data) -> URL? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["backends"] as? [[String: Any]],
              let row = rows.first(where: { ($0["name"] as? String) == "grok" }),
              row["ready"] as? Bool == true,
              let endpoint = row["endpoint"] as? String,
              let url = URL(string: endpoint), url.scheme == "http",
              let host = url.host?.lowercased(), ["127.0.0.1", "localhost"].contains(host),
              url.user == nil, url.password == nil, url.port != nil else { return nil }
        return URL(string: "http://\(host):\(url.port!)")
    }

    public static func isGrokSubscriptionBridge(_ health: Data) -> Bool {
        guard let health = try? JSONSerialization.jsonObject(with: health) as? [String: Any] else { return false }
        return health["provider"] as? String == "grok" && health["credential_mode"] as? String == "subscription"
    }

    public static func addingGrokBridgeUsage(health: Data, usage: Data, to snapshot: AgentRouteUsageSnapshot, now: Date = Date()) -> AgentRouteUsageSnapshot {
        guard isGrokSubscriptionBridge(health),
              let usage = try? JSONSerialization.jsonObject(with: usage) as? [String: Any],
              usage["error"] == nil,
              let percent = number(usage["used_percent"]), percent.isFinite, percent >= 0,
              let observed = number(usage["observed_at"]), observed <= now.timeIntervalSince1970 + 60,
              now.timeIntervalSince1970 - observed <= 120,
              let index = snapshot.accounts.firstIndex(where: { $0.provider.lowercased() == "grok" }) else { return snapshot }
        let previous = snapshot.accounts[index]
        let updated = AgentRouteAccountUsage(provider: previous.provider, name: previous.name,
            isDefault: previous.isDefault, status: "live", detail: "",
            windows: [AgentRouteUsageWindow(label: "Subscription", usedPercent: percent, resetsAt: date(usage["resets_at"]))])
        var accounts = snapshot.accounts
        accounts[index] = updated
        return AgentRouteUsageSnapshot(accounts: accounts, fetchedAt: snapshot.fetchedAt, supplementalWarning: snapshot.supplementalWarning)
    }

    static func windowLabel(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != "—" else { return "Usage" }
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    private static func rank(_ state: AgentRouteAccountState) -> Int {
        switch state {
        case .live: return 0
        case .stale: return 1
        case .unavailable: return 2
        case .exhausted: return 3
        }
    }

    private static func number(_ value: Any?) -> Double? {
        // JSON 0 and 1 bridge to Bool too, so check the underlying CF type.
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    /// AgentRoute reports resets as epoch seconds for GPT and ISO 8601 for Claude.
    static func date(_ value: Any?) -> Date? {
        if let seconds = number(value), seconds > 0 {
            return Date(timeIntervalSince1970: seconds > 10_000_000_000 ? seconds / 1000 : seconds)
        }
        guard let string = value as? String else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}

public enum AgentRouteUsageFormatter {
    public static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))%"
    }

    /// "45m", "3h 12m", "2d 4h"; nil once the reset has passed.
    public static func timeUntil(_ date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        guard minutes > 0 else { return nil }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
        }
        let days = hours / 24
        let restHours = hours % 24
        return restHours == 0 ? "\(days)d" : "\(days)d \(restHours)h"
    }
}

/// Finds and runs the AgentRoute CLI. Menu bar apps start with a minimal PATH,
/// so the usual install locations are searched as well.
public struct AgentRouteUsageClient: Sendable {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> AgentRouteUsageClient? {
        let home = environment["HOME"] ?? fileManager.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let explicit = environment["OVERWATCHR_AGENTROUTE_BIN"], !explicit.isEmpty {
            candidates.append(explicit)
        }
        if let routeHome = environment["AGENTROUTE_HOME"], !routeHome.isEmpty {
            candidates.append("\(routeHome)/bin/agentroute")
        }
        candidates += (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/agentroute" }
        candidates += [
            "\(home)/.agentroute/bin/agentroute",
            "\(home)/.local/bin/agentroute",
            "/opt/homebrew/bin/agentroute",
            "/usr/local/bin/agentroute",
        ]
        return candidates
            .first { fileManager.isExecutableFile(atPath: $0) }
            .map { AgentRouteUsageClient(executable: URL(fileURLWithPath: $0)) }
    }

    public static let arguments = ["account", "list", "--json"]
    public static let capacityArguments = ["capacity", "status", "--json"]
    public static let backendArguments = ["backend", "list", "--json"]

    /// Blocking; call off the main thread. Live quota probes take several seconds.
    public func fetch(timeout: TimeInterval = 60, now: @escaping () -> Date = Date.init) throws -> AgentRouteUsageSnapshot {
        let accounts = try AgentRouteUsageParser.parse(run(Self.arguments, timeout: timeout), fetchedAt: now())
        do {
            let capacity = try AgentRouteUsageParser.addingSubscriptionCapacity(run(Self.capacityArguments, timeout: timeout), to: accounts)
            if let grok = capacity.accounts.first(where: { $0.provider.lowercased() == "grok" }), grok.peakPercent == nil,
               let backendData = try? run(Self.backendArguments, timeout: timeout),
               let base = AgentRouteUsageParser.grokBridgeURL(backendData),
               let health = Self.readLoopback(base.appendingPathComponent("healthz")),
               AgentRouteUsageParser.isGrokSubscriptionBridge(health),
               let usage = Self.readLoopback(base.appendingPathComponent("usage")) {
                return AgentRouteUsageParser.addingGrokBridgeUsage(health: health, usage: usage, to: capacity, now: now())
            }
            return capacity
        } catch {
            return AgentRouteUsageSnapshot(accounts: accounts.accounts, fetchedAt: accounts.fetchedAt,
                                           supplementalWarning: "Grok usage could not be refreshed.")
        }
    }

    private func run(_ arguments: [String], timeout: TimeInterval) throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["NO_COLOR"] = "1"
        environment["COLUMNS"] = "400"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()

        let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timer.cancel()

        guard process.terminationReason == .exit else {
            throw AgentRouteUsageClientError.timedOut
        }
        guard process.terminationStatus == 0 else {
            throw AgentRouteUsageClientError.failed(process.terminationStatus)
        }
        return data
    }

    private static func readLoopback(_ url: URL) -> Data? {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let done = DispatchSemaphore(value: 0)
        let result = LoopbackResult()
        let task = session.dataTask(with: request) { data, response, _ in
            if let response = response as? HTTPURLResponse, response.statusCode == 200,
               let data, data.count <= 65_536 { result.data = data }
            done.signal()
        }
        task.resume()
        guard done.wait(timeout: .now() + 11) == .success else { task.cancel(); return nil }
        return result.data
    }
}

private final class LoopbackResult: @unchecked Sendable { var data: Data? }

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public enum AgentRouteUsageClientError: Error, LocalizedError, Equatable {
    case notInstalled
    case timedOut
    case failed(Int32)

    public var errorDescription: String? {
        switch self {
        case .notInstalled: return "AgentRoute is not installed or could not be found."
        case .timedOut: return "AgentRoute did not answer in time."
        case .failed(let code): return "AgentRoute exited with status \(code)."
        }
    }
}

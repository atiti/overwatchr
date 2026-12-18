#if os(macOS)
import Foundation
import OverwatchrCore

struct AgentRouteUsageState: Equatable {
    var snapshot: AgentRouteUsageSnapshot?
    var errorMessage: String?
    var isRefreshing = false
    var executablePath: String?
}

/// Polls `agentroute account list --json` while the option is on. Live quota
/// probes take several seconds, so reads run off the main thread and never overlap.
@MainActor
final class AgentRouteUsageMonitor {
    var onChange: ((AgentRouteUsageState) -> Void)?

    private(set) var state = AgentRouteUsageState() {
        didSet { if state != oldValue { onChange?(state) } }
    }
    private var enabled = false
    private var timer: Timer?
    private let interval: TimeInterval
    private let freshness: TimeInterval

    init(interval: TimeInterval = 300, freshness: TimeInterval = 60) {
        self.interval = interval
        self.freshness = freshness
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else { return }
        self.enabled = enabled
        timer?.invalidate()
        timer = nil
        guard enabled else {
            state = AgentRouteUsageState()
            return
        }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh(force: true)
    }

    /// Without `force`, skips the read when the last one is still fresh.
    func refresh(force: Bool) {
        guard enabled, !state.isRefreshing else { return }
        if !force, let fetchedAt = state.snapshot?.fetchedAt, Date().timeIntervalSince(fetchedAt) < freshness {
            return
        }
        guard let client = AgentRouteUsageClient.locate() else {
            state.executablePath = nil
            state.errorMessage = AgentRouteUsageClientError.notInstalled.localizedDescription
            return
        }
        state.executablePath = client.executable.path
        state.isRefreshing = true
        Task.detached(priority: .utility) { [weak self] in
            let result = Result { try client.fetch() }
            await self?.finish(result)
        }
    }

    private func finish(_ result: Result<AgentRouteUsageSnapshot, Error>) {
        state.isRefreshing = false
        guard enabled else { return }
        switch result {
        case .success(let snapshot):
            state.snapshot = snapshot
            state.errorMessage = snapshot.supplementalWarning
        case .failure(let error):
            state.errorMessage = error.localizedDescription
        }
    }
}
#endif

import Foundation
import Observation
import os

enum BridgeConnectionStatus: Sendable, Equatable {
    case disconnected
    case connecting
    case connected
    case error(String)
}

@Observable
@MainActor
final class BridgeConnection: Identifiable {
    private static let logger = Logger(subsystem: "com.huebar", category: "BridgeConnection")
    static let defaultRefreshInterval: TimeInterval = 30

    let id: String
    var name: String
    let client: HueAPIClient
    var status: BridgeConnectionStatus = .disconnected
    /// Base delay before the first reconnect attempt after a failure.
    private let initialRetryDelay: Duration
    /// Upper bound on the reconnect delay; exponential growth is clamped here.
    private let maxRetryDelay: Duration
    /// Minimum time between user-triggered full refresh attempts.
    private let minimumRefreshInterval: TimeInterval
    private let currentDate: @MainActor () -> Date
    /// Number of consecutive failed connection attempts since the last successful connect.
    @ObservationIgnored private var retryAttempt: Int = 0
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var lastFetchAllAttemptAt: Date?
    @ObservationIgnored private var connectionAttemptID: UUID?

    init(
        credentials: BridgeCredentials,
        initialRetryDelay: Duration = .seconds(5),
        maxRetryDelay: Duration = .seconds(300),
        minimumRefreshInterval: TimeInterval = BridgeConnection.defaultRefreshInterval,
        currentDate: @escaping @MainActor () -> Date = Date.init
    ) throws {
        self.id = credentials.id
        self.name = credentials.name
        self.initialRetryDelay = initialRetryDelay
        self.maxRetryDelay = maxRetryDelay
        self.minimumRefreshInterval = minimumRefreshInterval
        self.currentDate = currentDate
        self.client = try HueAPIClient(bridgeIP: credentials.bridgeIP, applicationKey: credentials.applicationKey)
        observeRequestFailures()
    }

    init(
        id: String,
        name: String,
        client: HueAPIClient,
        initialRetryDelay: Duration = .seconds(5),
        maxRetryDelay: Duration = .seconds(300),
        minimumRefreshInterval: TimeInterval = BridgeConnection.defaultRefreshInterval,
        currentDate: @escaping @MainActor () -> Date = Date.init
    ) {
        self.id = id
        self.name = name
        self.client = client
        self.initialRetryDelay = initialRetryDelay
        self.maxRetryDelay = maxRetryDelay
        self.minimumRefreshInterval = minimumRefreshInterval
        self.currentDate = currentDate
        observeRequestFailures()
    }

    private func observeRequestFailures() {
        client.requestFailureHandler = { [weak self] message in
            guard let self, self.status == .connected else { return }
            self.failConnection(message)
        }
    }

    /// Connect to the bridge: fetch all data and start event stream
    func connect() async {
        guard status != .connected, status != .connecting else { return }
        reconnectTask?.cancel()
        reconnectTask = nil
        let attemptID = UUID()
        connectionAttemptID = attemptID
        status = .connecting
        Self.logger.info("Connecting to bridge \(self.id, privacy: .private)")
        markFetchAllAttempt()
        await client.fetchAll()
        guard connectionAttemptID == attemptID else { return }
        if let error = client.lastError {
            failConnection(error)
        } else {
            status = .connected
            retryAttempt = 0
            Self.logger.info("Bridge \(self.id, privacy: .private) connection restored")
            client.startEventStream()
        }
    }

    /// Refresh bridge state even when the bridge is already connected.
    func refresh() async {
        guard status != .connecting, shouldStartRefresh() else { return }
        switch status {
        case .connected:
            await refreshConnectedBridge()
        case .disconnected, .error:
            await connect()
        case .connecting:
            return
        }
    }

    /// Disconnect from the bridge
    func disconnect() {
        connectionAttemptID = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        retryAttempt = 0
        client.stopEventStream()
        status = .disconnected
    }

    /// Compute an exponentially growing retry delay, capped at `maximum`.
    /// Pure function exposed for unit testing the back-off curve.
    static func computeRetryDelay(attempt: Int, initial: Duration, maximum: Duration) -> Duration {
        // Treat any negative attempt as the first attempt so callers can't accidentally negate the back-off.
        let safeAttempt = max(0, attempt)
        // Once the cap dominates, stop scaling — this also prevents `1 << exponent` from blowing past Int64.
        guard initial > .zero, initial < maximum else { return maximum }
        var delay = initial
        for _ in 0..<safeAttempt {
            delay = delay * 2
            if delay >= maximum { return maximum }
        }
        return delay
    }

    private func refreshConnectedBridge() async {
        reconnectTask?.cancel()
        reconnectTask = nil
        let attemptID = UUID()
        connectionAttemptID = attemptID
        markFetchAllAttempt()
        await client.fetchAll()
        guard connectionAttemptID == attemptID else { return }
        if let error = client.lastError {
            failConnection(error)
        } else {
            status = .connected
            retryAttempt = 0
        }
    }

    private func shouldStartRefresh() -> Bool {
        guard minimumRefreshInterval > 0, let lastFetchAllAttemptAt else { return true }
        return currentDate().timeIntervalSince(lastFetchAllAttemptAt) >= minimumRefreshInterval
    }

    private func markFetchAllAttempt() {
        lastFetchAllAttemptAt = currentDate()
    }

    private func failConnection(_ message: String) {
        if case .error = status { return }
        status = .error(message)
        client.stopEventStream()
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        let delay = Self.computeRetryDelay(
            attempt: retryAttempt,
            initial: initialRetryDelay,
            maximum: maxRetryDelay
        )
        retryAttempt += 1
        Self.logger.warning("Bridge \(self.id, privacy: .private) unavailable; reconnect attempt \(self.retryAttempt) in \(String(describing: delay), privacy: .public)")
        reconnectTask = Task { [weak self, delay] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            await self?.retryConnection()
        }
    }

    private func retryConnection() async {
        reconnectTask = nil
        await connect()
    }
}

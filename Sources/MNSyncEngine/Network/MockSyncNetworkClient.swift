import Foundation

// MARK: - MockSyncNetworkClient

/// A controllable mock for unit testing. Inject failures, delays, and conflicts.
public actor MockSyncNetworkClient: SyncNetworkClientProtocol {

    // MARK: Configuration

    public var shouldFailPush = false
    public var shouldFailPull = false
    public var pushError: SyncError = .networkUnavailable
    public var pullError: SyncError = .networkUnavailable
    public var simulatedDelay: TimeInterval = 0
    public var conflictsToReturn: [SyncConflict] = []
    public var remoteChangesToReturn: [SyncChange] = []

    // MARK: Tracking

    public private(set) var pushCallCount = 0
    public private(set) var pullCallCount = 0
    public private(set) var lastPushedChanges: [SyncChange] = []
    public private(set) var lastPullDate: Date?

    public init() {}

    // MARK: Protocol

    public func push(changes: [SyncChange]) async throws -> PushResponse {
        pushCallCount += 1
        lastPushedChanges = changes

        if simulatedDelay > 0 {
            try? await Task.sleep(for: .seconds(simulatedDelay))
        }

        if shouldFailPush { throw pushError }

        let accepted = changes.map { $0.id }
        return PushResponse(accepted: accepted, conflicts: conflictsToReturn)
    }

    public func pull(since date: Date?) async throws -> [SyncChange] {
        pullCallCount += 1
        lastPullDate = date

        if simulatedDelay > 0 {
            try? await Task.sleep(for: .seconds(simulatedDelay))
        }

        if shouldFailPull { throw pullError }

        return remoteChangesToReturn
    }

    public func fetchRecord(id: String, entityType: String) async throws -> Data {
        Data()
    }

    // MARK: Helpers

    public func reset() {
        pushCallCount = 0
        pullCallCount = 0
        lastPushedChanges = []
        lastPullDate = nil
        shouldFailPush = false
        shouldFailPull = false
        conflictsToReturn = []
        remoteChangesToReturn = []
    }
}

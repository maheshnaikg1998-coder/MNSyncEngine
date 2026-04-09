import Foundation

// MARK: - SyncEngineDelegate

public protocol SyncEngineDelegate: AnyObject, Sendable {
    func syncEngine(_ engine: SyncEngine, didStartSyncFor entityTypes: [String])
    func syncEngine(_ engine: SyncEngine, didFinishSyncWith result: SyncResult)
    func syncEngine(_ engine: SyncEngine, didEncounterConflict conflict: SyncConflict)
    func syncEngine(_ engine: SyncEngine, requiresConflictResolution conflict: SyncConflict) async -> ConflictResolution
}

// MARK: - SyncResult

public struct SyncResult: Sendable {
    public let syncedCount: Int
    public let failedCount: Int
    public let conflictCount: Int
    public let duration: TimeInterval
    public let errors: [SyncError]

    public var isSuccessful: Bool { failedCount == 0 }

    public init(
        syncedCount: Int,
        failedCount: Int,
        conflictCount: Int,
        duration: TimeInterval,
        errors: [SyncError] = []
    ) {
        self.syncedCount = syncedCount
        self.failedCount = failedCount
        self.conflictCount = conflictCount
        self.duration = duration
        self.errors = errors
    }
}

// MARK: - SyncConflict

public struct SyncConflict: Sendable {
    public let recordID: String
    public let entityType: String
    public let localData: Data
    public let serverData: Data
    public let localUpdatedAt: Date
    public let serverUpdatedAt: Date
}

// MARK: - ConflictResolution

public enum ConflictResolution: Sendable {
    case useLocal
    case useServer
    case merge(Data)
}

// MARK: - SyncEngineState

public enum SyncEngineState: Sendable {
    case idle
    case syncing
    case paused
    case error(SyncError)
}

// MARK: - SyncEngine

/// The main actor that orchestrates offline-first sync.
/// Thread-safe by design — all mutable state is isolated to this actor.
public actor SyncEngine {

    // MARK: Public State

    public private(set) var state: SyncEngineState = .idle
    public private(set) var lastSyncedAt: Date?
    public private(set) var pendingChangesCount: Int = 0

    // MARK: Dependencies

    private let configuration: SyncConfiguration
    private let localStore: LocalStoreProtocol
    private let networkClient: SyncNetworkClientProtocol
    private let conflictResolver: ConflictResolverProtocol
    private let changeQueue: ChangeQueueProtocol

    // MARK: Private

    private var pollingTask: Task<Void, Never>?
    private var retryAttempts: [String: Int] = [:]
    private weak var delegate: (any SyncEngineDelegate)?

    // MARK: Init

    public init(
        configuration: SyncConfiguration,
        localStore: LocalStoreProtocol,
        networkClient: SyncNetworkClientProtocol,
        conflictResolver: ConflictResolverProtocol,
        changeQueue: ChangeQueueProtocol
    ) {
        self.configuration = configuration
        self.localStore = localStore
        self.networkClient = networkClient
        self.conflictResolver = conflictResolver
        self.changeQueue = changeQueue
    }

    // MARK: Public API

    /// Start the sync engine. Begins polling and processing the change queue.
    public func start() {
        guard case .idle = state else { return }
        state = .syncing
        startPolling()
        SyncLogger.log("SyncEngine started.")
    }

    /// Pause sync. Pending changes are preserved.
    public func pause() {
        pollingTask?.cancel()
        pollingTask = nil
        state = .paused
        SyncLogger.log("SyncEngine paused.")
    }

    /// Resume from paused state.
    public func resume() {
        guard case .paused = state else { return }
        state = .syncing
        startPolling()
        SyncLogger.log("SyncEngine resumed.")
    }

    /// Force an immediate sync cycle regardless of polling interval.
    @discardableResult
    public func syncNow() async -> SyncResult {
        SyncLogger.log("Manual sync triggered.")
        return await performSyncCycle()
    }

    /// Enqueue a local change to be synced.
    public func enqueue(_ change: SyncChange) async throws {
        try await changeQueue.enqueue(change)
        pendingChangesCount = await changeQueue.pendingCount()
        SyncLogger.log("Enqueued change: \(change.changeType.rawValue) for \(change.entityType):\(change.id)")
    }

    /// Set the delegate for conflict resolution callbacks.
    public func setDelegate(_ delegate: any SyncEngineDelegate) {
        self.delegate = delegate
    }

    // MARK: Private — Polling

    private func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.performSyncCycle()
                try? await Task.sleep(for: .seconds(await self.configuration.pollingInterval))
            }
        }
    }

    // MARK: Private — Sync Cycle

    @discardableResult
    private func performSyncCycle() async -> SyncResult {
        let start = Date()
        var syncedCount = 0
        var failedCount = 0
        var conflictCount = 0
        var errors: [SyncError] = []

        // 1. Push local changes
        let pending = await (try? changeQueue.pendingChanges()) ?? []

        let batches = pending.chunked(into: configuration.batchSize)

        for batch in batches {
            do {
                let response = try await networkClient.push(changes: batch)

                for item in response.accepted {
                    try? await changeQueue.markSynced(id: item)
                    retryAttempts[item] = nil
                    syncedCount += 1
                }

                for conflict in response.conflicts {
                    conflictCount += 1
                    await handleConflict(conflict)
                }

            } catch let error as SyncError {
                errors.append(error)
                failedCount += batch.count
                SyncLogger.log("Batch push failed: \(error.localizedDescription)", level: .error)

                if error.isRetryable {
                    for change in batch {
                        let attempts = (retryAttempts[change.id] ?? 0) + 1
                        retryAttempts[change.id] = attempts
                        if attempts >= configuration.maxRetryAttempts {
                            try? await changeQueue.markFailed(id: change.id)
                            errors.append(.retryLimitExceeded(recordID: change.id, attempts: attempts))
                        }
                    }
                }
            } catch {
                errors.append(.unknown(error))
                failedCount += batch.count
            }
        }

        // 2. Pull remote changes
        do {
            let remoteChanges = try await networkClient.pull(since: lastSyncedAt)
            for change in remoteChanges {
                try await localStore.apply(change: change)
                syncedCount += 1
            }
        } catch let error as SyncError {
            errors.append(error)
            SyncLogger.log("Pull failed: \(error.localizedDescription)", level: .error)
        } catch {
            errors.append(.unknown(error))
        }

        lastSyncedAt = Date()
        pendingChangesCount = await (try? changeQueue.pendingCount()) ?? 0

        let result = SyncResult(
            syncedCount: syncedCount,
            failedCount: failedCount,
            conflictCount: conflictCount,
            duration: Date().timeIntervalSince(start),
            errors: errors
        )

        SyncLogger.log("Sync cycle complete: \(syncedCount) synced, \(failedCount) failed, \(conflictCount) conflicts in \(String(format: "%.2f", result.duration))s")

        return result
    }

    // MARK: Private — Conflict Handling

    private func handleConflict(_ conflict: SyncConflict) async {
        let resolved: ConflictResolution

        if let delegate = delegate {
            resolved = await delegate.syncEngine(self, requiresConflictResolution: conflict)
        } else {
            resolved = conflictResolver.resolve(conflict)
        }

        switch resolved {
        case .useLocal:
            SyncLogger.log("Conflict resolved: keeping local for \(conflict.recordID)")
        case .useServer:
            try? await localStore.applyServerData(conflict.serverData, forID: conflict.recordID)
            SyncLogger.log("Conflict resolved: applying server data for \(conflict.recordID)")
        case .merge(let merged):
            try? await localStore.applyServerData(merged, forID: conflict.recordID)
            SyncLogger.log("Conflict resolved: merged data applied for \(conflict.recordID)")
        }
    }
}

// MARK: - Array Chunk Helper

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

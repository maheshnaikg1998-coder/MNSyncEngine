import Foundation

// MARK: - QueuedChange

private struct QueuedChange {
    let change: SyncChange
    var status: QueueStatus
    var attempts: Int
}

private enum QueueStatus {
    case pending
    case inFlight
    case synced
    case failed
}

// MARK: - InMemoryChangeQueue

/// In-memory change queue. Thread-safe via actor isolation.
/// For production, swap this out for a SQLite-backed queue so changes
/// survive app termination.
public actor InMemoryChangeQueue: ChangeQueueProtocol {

    private var queue: [String: QueuedChange] = [:]

    public init() {}

    public func enqueue(_ change: SyncChange) async throws {
        queue[change.id] = QueuedChange(change: change, status: .pending, attempts: 0)
    }

    public func pendingChanges() async throws -> [SyncChange] {
        queue.values
            .filter { $0.status == .pending }
            .sorted { $0.change.timestamp < $1.change.timestamp }
            .map { $0.change }
    }

    public func markSynced(id: String) async throws {
        queue[id]?.status = .synced
    }

    public func markFailed(id: String) async throws {
        queue[id]?.status = .failed
    }

    public func pendingCount() async throws -> Int {
        queue.values.filter { $0.status == .pending }.count
    }

    public func clear() async throws {
        queue.removeAll()
    }

    // MARK: Test helpers

    public func allChanges() -> [SyncChange] {
        queue.values.map { $0.change }
    }

    public func failedChanges() -> [SyncChange] {
        queue.values.filter { $0.status == .failed }.map { $0.change }
    }

    public func syncedChanges() -> [SyncChange] {
        queue.values.filter { $0.status == .synced }.map { $0.change }
    }
}

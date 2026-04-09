import Foundation

// MARK: - LocalStoreProtocol

/// Abstracts the local persistence layer (Core Data, SQLite, etc).
public protocol LocalStoreProtocol: Actor {

    /// Apply a remote change to local storage.
    func apply(change: SyncChange) async throws

    /// Overwrite a local record with raw server data.
    func applyServerData(_ data: Data, forID id: String) async throws

    /// Fetch all records of a given entity type that have changed since a date.
    func fetchChangedRecords(for entityType: String, since date: Date?) async throws -> [SyncChange]

    /// Mark a record as deleted locally.
    func markDeleted(id: String, entityType: String) async throws

    /// Fetch sync metadata for a record.
    func metadata(for id: String) async -> SyncMetadata?

    /// Save or update sync metadata.
    func save(metadata: SyncMetadata) async throws
}

// MARK: - SyncNetworkClientProtocol

/// Abstracts the network transport layer.
public protocol SyncNetworkClientProtocol: Actor {

    /// Push a batch of local changes to the server.
    func push(changes: [SyncChange]) async throws -> PushResponse

    /// Pull remote changes since a given date.
    func pull(since date: Date?) async throws -> [SyncChange]

    /// Fetch a single record from the server.
    func fetchRecord(id: String, entityType: String) async throws -> Data
}

// MARK: - PushResponse

public struct PushResponse: Sendable {
    public let accepted: [String]
    public let conflicts: [SyncConflict]
    public let rejected: [String]

    public init(accepted: [String], conflicts: [SyncConflict] = [], rejected: [String] = []) {
        self.accepted = accepted
        self.conflicts = conflicts
        self.rejected = rejected
    }
}

// MARK: - ConflictResolverProtocol

/// Decides how to resolve a conflict when no delegate is set.
public protocol ConflictResolverProtocol: Sendable {
    func resolve(_ conflict: SyncConflict) -> ConflictResolution
}

// MARK: - ChangeQueueProtocol

/// Manages the queue of pending local changes waiting to be synced.
public protocol ChangeQueueProtocol: Actor {

    /// Add a change to the queue.
    func enqueue(_ change: SyncChange) async throws

    /// Return all pending (unsynced) changes.
    func pendingChanges() async throws -> [SyncChange]

    /// Mark a change as successfully synced.
    func markSynced(id: String) async throws

    /// Mark a change as permanently failed.
    func markFailed(id: String) async throws

    /// Total number of pending changes.
    func pendingCount() async throws -> Int

    /// Clear all changes from the queue.
    func clear() async throws
}

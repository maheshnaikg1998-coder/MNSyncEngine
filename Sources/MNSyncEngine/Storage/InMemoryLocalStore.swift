import Foundation

// MARK: - InMemoryLocalStore

/// A lightweight in-memory store. Use this for testing or as a reference
/// implementation before wiring in Core Data.
public actor InMemoryLocalStore: LocalStoreProtocol {

    private var records: [String: Data] = [:]
    private var metadata: [String: SyncMetadata] = [:]
    private var changeLog: [SyncChange] = []

    public init() {}

    public func apply(change: SyncChange) async throws {
        switch change.changeType {
        case .insert, .update:
            records[change.id] = change.payload
            var meta = metadata[change.id] ?? SyncMetadata(
                recordID: change.id,
                entityType: change.entityType
            )
            meta.serverVersion = change.localVersion
            meta.syncStatus = .synced
            meta.lastSyncedAt = Date()
            metadata[change.id] = meta
        case .delete:
            records.removeValue(forKey: change.id)
            metadata[change.id]?.syncStatus = .deleted
        }
        changeLog.append(change)
    }

    public func applyServerData(_ data: Data, forID id: String) async throws {
        records[id] = data
        metadata[id]?.syncStatus = .synced
        metadata[id]?.lastSyncedAt = Date()
    }

    public func fetchChangedRecords(for entityType: String, since date: Date?) async throws -> [SyncChange] {
        let cutoff = date ?? .distantPast
        return changeLog.filter {
            $0.entityType == entityType && $0.timestamp > cutoff
        }
    }

    public func markDeleted(id: String, entityType: String) async throws {
        records.removeValue(forKey: id)
        metadata[id]?.syncStatus = .deleted
    }

    public func metadata(for id: String) async -> SyncMetadata? {
        metadata[id]
    }

    public func save(metadata newMeta: SyncMetadata) async throws {
        metadata[newMeta.recordID] = newMeta
    }

    // MARK: Test helpers

    public func recordCount() -> Int { records.count }
    public func allChanges() -> [SyncChange] { changeLog }
    public func reset() {
        records.removeAll()
        metadata.removeAll()
        changeLog.removeAll()
    }
}

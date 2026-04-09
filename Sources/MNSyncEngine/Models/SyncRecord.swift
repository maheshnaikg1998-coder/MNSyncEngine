import Foundation

// MARK: - SyncRecord

/// Represents a single record that participates in sync.
/// Any model that conforms to this can be managed by the engine.
public protocol SyncRecord: Codable, Identifiable, Sendable {
    var id: String { get }
    var updatedAt: Date { get }
    var isDeleted: Bool { get }
}

// MARK: - SyncMetadata

/// Tracks sync state for a single record.
public struct SyncMetadata: Codable, Sendable {
    public let recordID: String
    public let entityType: String
    public var localVersion: Int
    public var serverVersion: Int
    public var syncStatus: SyncStatus
    public var lastSyncedAt: Date?
    public var conflictPolicy: ConflictPolicy

    public init(
        recordID: String,
        entityType: String,
        localVersion: Int = 1,
        serverVersion: Int = 0,
        syncStatus: SyncStatus = .pending,
        lastSyncedAt: Date? = nil,
        conflictPolicy: ConflictPolicy = .serverWins
    ) {
        self.recordID = recordID
        self.entityType = entityType
        self.localVersion = localVersion
        self.serverVersion = serverVersion
        self.syncStatus = syncStatus
        self.lastSyncedAt = lastSyncedAt
        self.conflictPolicy = conflictPolicy
    }
}

// MARK: - SyncStatus

public enum SyncStatus: String, Codable, Sendable {
    case synced
    case pending
    case inFlight
    case conflict
    case failed
    case deleted
}

// MARK: - ConflictPolicy

public enum ConflictPolicy: String, Codable, Sendable {
    case serverWins
    case clientWins
    case latestTimestampWins
    case manual
}

// MARK: - SyncChange

/// Represents a single change to be synced.
public struct SyncChange: Codable, Sendable {
    public let id: String
    public let entityType: String
    public let changeType: ChangeType
    public let payload: Data
    public let timestamp: Date
    public let localVersion: Int

    public init(
        id: String = UUID().uuidString,
        entityType: String,
        changeType: ChangeType,
        payload: Data,
        timestamp: Date = Date(),
        localVersion: Int
    ) {
        self.id = id
        self.entityType = entityType
        self.changeType = changeType
        self.payload = payload
        self.timestamp = timestamp
        self.localVersion = localVersion
    }
}

// MARK: - ChangeType

public enum ChangeType: String, Codable, Sendable {
    case insert
    case update
    case delete
}

// MARK: - SyncDelta

/// A diff between local and server state — only changed fields travel over the wire.
public struct SyncDelta: Codable, Sendable {
    public let recordID: String
    public let entityType: String
    public let changedFields: [String: AnyCodableValue]
    public let baseVersion: Int
    public let timestamp: Date

    public init(
        recordID: String,
        entityType: String,
        changedFields: [String: AnyCodableValue],
        baseVersion: Int,
        timestamp: Date = Date()
    ) {
        self.recordID = recordID
        self.entityType = entityType
        self.changedFields = changedFields
        self.baseVersion = baseVersion
        self.timestamp = timestamp
    }
}

// MARK: - AnyCodableValue (type-erased JSON value)

public enum AnyCodableValue: Codable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil()        { self = .null }
        else if let v = try? container.decode(Bool.self)   { self = .bool(v) }
        else if let v = try? container.decode(Int.self)    { self = .int(v) }
        else if let v = try? container.decode(Double.self) { self = .double(v) }
        else if let v = try? container.decode(String.self) { self = .string(v) }
        else { self = .null }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .int(let v):    try container.encode(v)
        case .double(let v): try container.encode(v)
        case .bool(let v):   try container.encode(v)
        case .null:          try container.encodeNil()
        }
    }
}

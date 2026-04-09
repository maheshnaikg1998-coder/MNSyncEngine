import Foundation

// MARK: - ServerWinsResolver

/// Always accepts the server version. Good for read-heavy, authoritative server data.
public struct ServerWinsResolver: ConflictResolverProtocol {
    public init() {}
    public func resolve(_ conflict: SyncConflict) -> ConflictResolution {
        .useServer
    }
}

// MARK: - ClientWinsResolver

/// Always keeps the local version. Good when offline edits should never be overwritten.
public struct ClientWinsResolver: ConflictResolverProtocol {
    public init() {}
    public func resolve(_ conflict: SyncConflict) -> ConflictResolution {
        .useLocal
    }
}

// MARK: - LatestTimestampResolver

/// Compares timestamps and keeps whichever record was updated most recently.
public struct LatestTimestampResolver: ConflictResolverProtocol {
    public init() {}
    public func resolve(_ conflict: SyncConflict) -> ConflictResolution {
        conflict.localUpdatedAt > conflict.serverUpdatedAt ? .useLocal : .useServer
    }
}

// MARK: - DeltaMergeResolver

/// Attempts a field-level merge. Where both sides changed the same field,
/// the server value wins. Where only one side changed a field, that change is kept.
/// Falls back to server wins if merge cannot be computed.
public struct DeltaMergeResolver: ConflictResolverProtocol {
    public init() {}

    public func resolve(_ conflict: SyncConflict) -> ConflictResolution {
        guard
            let local  = try? JSONSerialization.jsonObject(with: conflict.localData)  as? [String: Any],
            let server = try? JSONSerialization.jsonObject(with: conflict.serverData) as? [String: Any]
        else {
            return .useServer
        }

        var merged = server
        for (key, localValue) in local {
            if server[key] == nil {
                merged[key] = localValue
            }
        }

        guard
            let mergedData = try? JSONSerialization.data(withJSONObject: merged)
        else {
            return .useServer
        }

        return .merge(mergedData)
    }
}

// MARK: - CompositeResolver

/// Chains multiple resolvers. The first one to return a non-server result wins.
public struct CompositeResolver: ConflictResolverProtocol {
    private let resolvers: [any ConflictResolverProtocol]

    public init(_ resolvers: [any ConflictResolverProtocol]) {
        self.resolvers = resolvers
    }

    public func resolve(_ conflict: SyncConflict) -> ConflictResolution {
        for resolver in resolvers {
            let resolution = resolver.resolve(conflict)
            if case .useServer = resolution { continue }
            return resolution
        }
        return .useServer
    }
}

import Foundation

// MARK: - SyncConfiguration

public struct SyncConfiguration: Sendable {

    /// Base URL of the sync API endpoint.
    public let baseURL: URL

    /// How often the engine polls for remote changes (in seconds). Default 30s.
    public let pollingInterval: TimeInterval

    /// Maximum number of retry attempts per record before marking as failed.
    public let maxRetryAttempts: Int

    /// Timeout for individual network requests.
    public let requestTimeout: TimeInterval

    /// Maximum number of changes to batch in a single sync request.
    public let batchSize: Int

    /// Whether to sync automatically on app foreground.
    public let syncOnForeground: Bool

    /// Whether to use delta sync (only changed fields) vs full record sync.
    public let useDeltaSync: Bool

    /// Custom HTTP headers to attach to every sync request (auth tokens etc).
    public let additionalHeaders: [String: String]

    public init(
        baseURL: URL,
        pollingInterval: TimeInterval = 30,
        maxRetryAttempts: Int = 3,
        requestTimeout: TimeInterval = 15,
        batchSize: Int = 50,
        syncOnForeground: Bool = true,
        useDeltaSync: Bool = true,
        additionalHeaders: [String: String] = [:]
    ) {
        self.baseURL = baseURL
        self.pollingInterval = pollingInterval
        self.maxRetryAttempts = maxRetryAttempts
        self.requestTimeout = requestTimeout
        self.batchSize = batchSize
        self.syncOnForeground = syncOnForeground
        self.useDeltaSync = useDeltaSync
        self.additionalHeaders = additionalHeaders
    }

    /// A sensible default for development / testing.
    public static func mock() -> SyncConfiguration {
        SyncConfiguration(
            baseURL: URL(string: "https://api.example.com/sync")!,
            pollingInterval: 5,
            maxRetryAttempts: 2,
            requestTimeout: 5,
            batchSize: 10
        )
    }
}

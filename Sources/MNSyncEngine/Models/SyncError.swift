import Foundation

// MARK: - SyncError

public enum SyncError: LocalizedError, Sendable {
    case networkUnavailable
    case serverError(statusCode: Int, message: String)
    case encodingFailed(reason: String)
    case decodingFailed(reason: String)
    case storageFailure(reason: String)
    case conflictUnresolved(recordID: String)
    case retryLimitExceeded(recordID: String, attempts: Int)
    case authenticationRequired
    case timeout
    case unknown(Error)

    public var errorDescription: String? {
        switch self {
        case .networkUnavailable:
            return "Network is unavailable. Changes will sync when connectivity is restored."
        case .serverError(let code, let message):
            return "Server returned \(code): \(message)"
        case .encodingFailed(let reason):
            return "Failed to encode record: \(reason)"
        case .decodingFailed(let reason):
            return "Failed to decode server response: \(reason)"
        case .storageFailure(let reason):
            return "Local storage error: \(reason)"
        case .conflictUnresolved(let id):
            return "Conflict could not be resolved automatically for record \(id)."
        case .retryLimitExceeded(let id, let attempts):
            return "Sync failed for \(id) after \(attempts) attempts."
        case .authenticationRequired:
            return "Authentication is required to sync."
        case .timeout:
            return "Sync request timed out."
        case .unknown(let error):
            return "Unexpected error: \(error.localizedDescription)"
        }
    }

    public var isRetryable: Bool {
        switch self {
        case .networkUnavailable, .timeout, .serverError(500..., _):
            return true
        default:
            return false
        }
    }
}

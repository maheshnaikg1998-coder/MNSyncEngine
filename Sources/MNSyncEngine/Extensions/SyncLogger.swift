import Foundation
import os.log

// MARK: - SyncLogger

public enum SyncLogger {

    public enum Level {
        case info, warning, error
    }

    private static let logger = Logger(subsystem: "com.mn.syncengine", category: "Sync")

    public static var isEnabled = true

    public static func log(_ message: String, level: Level = .info) {
        guard isEnabled else { return }
        switch level {
        case .info:    logger.info("ℹ️ \(message)")
        case .warning: logger.warning("⚠️ \(message)")
        case .error:   logger.error("❌ \(message)")
        }
    }
}

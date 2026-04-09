import Foundation

// MARK: - DeltaCalculator

/// Computes a field-level diff between two JSON payloads.
/// Only changed fields are included in the delta, reducing bandwidth.
public struct DeltaCalculator: Sendable {

    public init() {}

    /// Compute a delta between old and new JSON payloads.
    /// Returns nil if no changes are detected.
    public func compute(
        old oldData: Data,
        new newData: Data,
        recordID: String,
        entityType: String
    ) -> SyncDelta? {

        guard
            let old = try? JSONSerialization.jsonObject(with: oldData) as? [String: Any],
            let new = try? JSONSerialization.jsonObject(with: newData) as? [String: Any]
        else {
            return nil
        }

        var changedFields: [String: AnyCodableValue] = [:]

        for (key, newValue) in new {
            let oldValue = old[key]
            if !isEqual(oldValue, newValue) {
                changedFields[key] = toAnyCodable(newValue)
            }
        }

        // Fields that were removed
        for key in old.keys where new[key] == nil {
            changedFields[key] = .null
        }

        guard !changedFields.isEmpty else { return nil }

        return SyncDelta(
            recordID: recordID,
            entityType: entityType,
            changedFields: changedFields,
            baseVersion: (old["version"] as? Int) ?? 0
        )
    }

    // MARK: Private

    private func isEqual(_ lhs: Any?, _ rhs: Any) -> Bool {
        switch (lhs, rhs) {
        case (nil, _):
            return false
        case (let l as String,  let r as String):  return l == r
        case (let l as Int,     let r as Int):     return l == r
        case (let l as Double,  let r as Double):  return l == r
        case (let l as Bool,    let r as Bool):    return l == r
        default:
            guard let lData = try? JSONSerialization.data(withJSONObject: lhs as Any),
                  let rData = try? JSONSerialization.data(withJSONObject: rhs)
            else { return false }
            return lData == rData
        }
    }

    private func toAnyCodable(_ value: Any) -> AnyCodableValue {
        switch value {
        case let v as String:  return .string(v)
        case let v as Int:     return .int(v)
        case let v as Double:  return .double(v)
        case let v as Bool:    return .bool(v)
        default:               return .null
        }
    }
}

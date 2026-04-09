import XCTest
@testable import MNSyncEngine

final class MNSyncEngineTests: XCTestCase {

    // MARK: - Helpers

    func makeSyncEngine(
        network: MockSyncNetworkClient = MockSyncNetworkClient()
    ) -> SyncEngine {
        SyncEngine(
            configuration: .mock(),
            localStore: InMemoryLocalStore(),
            networkClient: network,
            conflictResolver: LatestTimestampResolver(),
            changeQueue: InMemoryChangeQueue()
        )
    }

    func makeSampleChange(
        id: String = UUID().uuidString,
        entityType: String = "Note",
        changeType: ChangeType = .insert
    ) -> SyncChange {
        let payload = try! JSONEncoder().encode(["title": "Test", "body": "Hello"])
        return SyncChange(
            id: id,
            entityType: entityType,
            changeType: changeType,
            payload: payload,
            localVersion: 1
        )
    }

    // MARK: - SyncChange Tests

    func test_syncChange_hasUniqueIDByDefault() {
        let a = makeSampleChange()
        let b = makeSampleChange()
        XCTAssertNotEqual(a.id, b.id)
    }

    func test_syncChange_encodesAndDecodes() throws {
        let change = makeSampleChange()
        let data = try JSONEncoder().encode(change)
        let decoded = try JSONDecoder().decode(SyncChange.self, from: data)
        XCTAssertEqual(change.id, decoded.id)
        XCTAssertEqual(change.entityType, decoded.entityType)
        XCTAssertEqual(change.changeType, decoded.changeType)
    }

    // MARK: - SyncMetadata Tests

    func test_syncMetadata_defaultStatus_isPending() {
        let meta = SyncMetadata(recordID: "1", entityType: "Note")
        XCTAssertEqual(meta.syncStatus, .pending)
    }

    func test_syncMetadata_defaultConflictPolicy_isServerWins() {
        let meta = SyncMetadata(recordID: "1", entityType: "Note")
        XCTAssertEqual(meta.conflictPolicy, .serverWins)
    }

    func test_syncMetadata_encodesAndDecodes() throws {
        let meta = SyncMetadata(recordID: "abc", entityType: "Task", localVersion: 3)
        let data = try JSONEncoder().encode(meta)
        let decoded = try JSONDecoder().decode(SyncMetadata.self, from: data)
        XCTAssertEqual(meta.recordID, decoded.recordID)
        XCTAssertEqual(meta.localVersion, decoded.localVersion)
    }

    // MARK: - InMemoryChangeQueue Tests

    func test_changeQueue_enqueueAndCount() async throws {
        let queue = InMemoryChangeQueue()
        try await queue.enqueue(makeSampleChange())
        try await queue.enqueue(makeSampleChange())
        let count = try await queue.pendingCount()
        XCTAssertEqual(count, 2)
    }

    func test_changeQueue_markSynced_reducesPendingCount() async throws {
        let queue = InMemoryChangeQueue()
        let change = makeSampleChange()
        try await queue.enqueue(change)
        try await queue.markSynced(id: change.id)
        let count = try await queue.pendingCount()
        XCTAssertEqual(count, 0)
    }

    func test_changeQueue_markFailed_doesNotCountAsPending() async throws {
        let queue = InMemoryChangeQueue()
        let change = makeSampleChange()
        try await queue.enqueue(change)
        try await queue.markFailed(id: change.id)
        let count = try await queue.pendingCount()
        XCTAssertEqual(count, 0)
    }

    func test_changeQueue_clear_removesAll() async throws {
        let queue = InMemoryChangeQueue()
        try await queue.enqueue(makeSampleChange())
        try await queue.enqueue(makeSampleChange())
        try await queue.clear()
        let count = try await queue.pendingCount()
        XCTAssertEqual(count, 0)
    }

    func test_changeQueue_pendingChanges_orderedByTimestamp() async throws {
        let queue = InMemoryChangeQueue()
        let old = SyncChange(id: "1", entityType: "Note", changeType: .insert,
                             payload: Data(), timestamp: Date(timeIntervalSinceNow: -100), localVersion: 1)
        let new = SyncChange(id: "2", entityType: "Note", changeType: .insert,
                             payload: Data(), timestamp: Date(), localVersion: 1)
        try await queue.enqueue(new)
        try await queue.enqueue(old)
        let pending = try await queue.pendingChanges()
        XCTAssertEqual(pending.first?.id, "1")
    }

    // MARK: - InMemoryLocalStore Tests

    func test_localStore_applyInsert_storesRecord() async throws {
        let store = InMemoryLocalStore()
        let change = makeSampleChange(changeType: .insert)
        try await store.apply(change: change)
        XCTAssertEqual(store.recordCount(), 1)
    }

    func test_localStore_applyDelete_removesRecord() async throws {
        let store = InMemoryLocalStore()
        let id = "record-1"
        try await store.apply(change: makeSampleChange(id: id, changeType: .insert))
        try await store.apply(change: makeSampleChange(id: id, changeType: .delete))
        XCTAssertEqual(store.recordCount(), 0)
    }

    func test_localStore_metadata_savedAndRetrieved() async throws {
        let store = InMemoryLocalStore()
        let meta = SyncMetadata(recordID: "r1", entityType: "Note", localVersion: 5)
        try await store.save(metadata: meta)
        let fetched = await store.metadata(for: "r1")
        XCTAssertEqual(fetched?.localVersion, 5)
    }

    func test_localStore_applyServerData_updatesRecord() async throws {
        let store = InMemoryLocalStore()
        let change = makeSampleChange(id: "r1", changeType: .insert)
        try await store.apply(change: change)
        let newData = Data("updated".utf8)
        try await store.applyServerData(newData, forID: "r1")
        XCTAssertEqual(store.recordCount(), 1)
    }

    // MARK: - ConflictResolver Tests

    func test_serverWinsResolver_alwaysReturnsServer() {
        let resolver = ServerWinsResolver()
        let conflict = makeSampleConflict(localIsNewer: true)
        if case .useServer = resolver.resolve(conflict) { } else {
            XCTFail("Expected .useServer")
        }
    }

    func test_clientWinsResolver_alwaysReturnsLocal() {
        let resolver = ClientWinsResolver()
        let conflict = makeSampleConflict(localIsNewer: false)
        if case .useLocal = resolver.resolve(conflict) { } else {
            XCTFail("Expected .useLocal")
        }
    }

    func test_latestTimestampResolver_picksNewerLocal() {
        let resolver = LatestTimestampResolver()
        let conflict = makeSampleConflict(localIsNewer: true)
        if case .useLocal = resolver.resolve(conflict) { } else {
            XCTFail("Expected .useLocal when local is newer")
        }
    }

    func test_latestTimestampResolver_picksNewerServer() {
        let resolver = LatestTimestampResolver()
        let conflict = makeSampleConflict(localIsNewer: false)
        if case .useServer = resolver.resolve(conflict) { } else {
            XCTFail("Expected .useServer when server is newer")
        }
    }

    func test_deltaMergeResolver_mergesNonOverlappingFields() {
        let resolver = DeltaMergeResolver()
        let local  = try! JSONSerialization.data(withJSONObject: ["title": "Local Title", "body": "Local Body"])
        let server = try! JSONSerialization.data(withJSONObject: ["title": "Server Title", "tags": ["swift"]])
        let conflict = SyncConflict(
            recordID: "1", entityType: "Note",
            localData: local, serverData: server,
            localUpdatedAt: Date(), serverUpdatedAt: Date()
        )
        let resolution = resolver.resolve(conflict)
        if case .merge(_) = resolution { } else {
            XCTFail("Expected .merge")
        }
    }

    // MARK: - DeltaCalculator Tests

    func test_deltaCalculator_detectsChangedField() {
        let calculator = DeltaCalculator()
        let old = try! JSONSerialization.data(withJSONObject: ["title": "Old"])
        let new = try! JSONSerialization.data(withJSONObject: ["title": "New"])
        let delta = calculator.compute(old: old, new: new, recordID: "1", entityType: "Note")
        XCTAssertNotNil(delta)
        XCTAssertTrue(delta?.changedFields.keys.contains("title") ?? false)
    }

    func test_deltaCalculator_returnsNilWhenNoChanges() {
        let calculator = DeltaCalculator()
        let data = try! JSONSerialization.data(withJSONObject: ["title": "Same"])
        let delta = calculator.compute(old: data, new: data, recordID: "1", entityType: "Note")
        XCTAssertNil(delta)
    }

    func test_deltaCalculator_detectsRemovedField() {
        let calculator = DeltaCalculator()
        let old = try! JSONSerialization.data(withJSONObject: ["title": "Title", "body": "Body"])
        let new = try! JSONSerialization.data(withJSONObject: ["title": "Title"])
        let delta = calculator.compute(old: old, new: new, recordID: "1", entityType: "Note")
        XCTAssertNotNil(delta)
        if case .null = delta?.changedFields["body"] { } else {
            XCTFail("Removed field should be .null")
        }
    }

    // MARK: - SyncError Tests

    func test_syncError_networkUnavailable_isRetryable() {
        XCTAssertTrue(SyncError.networkUnavailable.isRetryable)
    }

    func test_syncError_timeout_isRetryable() {
        XCTAssertTrue(SyncError.timeout.isRetryable)
    }

    func test_syncError_serverError500_isRetryable() {
        XCTAssertTrue(SyncError.serverError(statusCode: 500, message: "Internal").isRetryable)
    }

    func test_syncError_serverError400_isNotRetryable() {
        XCTAssertFalse(SyncError.serverError(statusCode: 400, message: "Bad Request").isRetryable)
    }

    func test_syncError_authenticationRequired_isNotRetryable() {
        XCTAssertFalse(SyncError.authenticationRequired.isRetryable)
    }

    func test_syncError_hasLocalizedDescription() {
        XCTAssertNotNil(SyncError.networkUnavailable.errorDescription)
        XCTAssertNotNil(SyncError.timeout.errorDescription)
        XCTAssertNotNil(SyncError.authenticationRequired.errorDescription)
    }

    // MARK: - SyncConfiguration Tests

    func test_syncConfiguration_mockHasValidURL() {
        let config = SyncConfiguration.mock()
        XCTAssertNotNil(config.baseURL)
    }

    func test_syncConfiguration_defaultBatchSize() {
        let config = SyncConfiguration(baseURL: URL(string: "https://example.com")!)
        XCTAssertEqual(config.batchSize, 50)
    }

    func test_syncConfiguration_defaultPollingInterval() {
        let config = SyncConfiguration(baseURL: URL(string: "https://example.com")!)
        XCTAssertEqual(config.pollingInterval, 30)
    }

    // MARK: - AnyCodableValue Tests

    func test_anyCodableValue_encodesString() throws {
        let value = AnyCodableValue.string("hello")
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(AnyCodableValue.self, from: data)
        if case .string(let s) = decoded { XCTAssertEqual(s, "hello") }
        else { XCTFail("Expected string") }
    }

    func test_anyCodableValue_encodesBool() throws {
        let value = AnyCodableValue.bool(true)
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(AnyCodableValue.self, from: data)
        if case .bool(let b) = decoded { XCTAssertTrue(b) }
        else { XCTFail("Expected bool") }
    }

    func test_anyCodableValue_encodesNull() throws {
        let value = AnyCodableValue.null
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(AnyCodableValue.self, from: data)
        if case .null = decoded { } else { XCTFail("Expected null") }
    }

    // MARK: - Private Helpers

    private func makeSampleConflict(localIsNewer: Bool) -> SyncConflict {
        let now = Date()
        return SyncConflict(
            recordID: UUID().uuidString,
            entityType: "Note",
            localData: Data("local".utf8),
            serverData: Data("server".utf8),
            localUpdatedAt:  localIsNewer ? now : now.addingTimeInterval(-60),
            serverUpdatedAt: localIsNewer ? now.addingTimeInterval(-60) : now
        )
    }
}

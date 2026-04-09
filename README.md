# MNSyncEngine

An offline-first sync engine for iOS, built entirely in Swift. Designed around Swift Concurrency — every component is an actor, every operation is async-safe. Drop it in, wire up your storage and network layers, and your app handles offline edits, background sync, and conflict resolution automatically.

![Swift](https://img.shields.io/badge/Swift-5.9-orange?logo=swift)
![Platform](https://img.shields.io/badge/iOS-16%2B-blue?logo=apple)
![SPM](https://img.shields.io/badge/Swift_Package_Manager-compatible-brightgreen)
![CI](https://github.com/maheshnaikg1998-coder/MNSyncEngine/actions/workflows/ci.yml/badge.svg)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

---

## The problem it solves

Most iOS apps that talk to a server assume connectivity. When the network drops, they break. MNSyncEngine flips that assumption: the app works offline first, and syncs when connectivity returns.

It handles:

- Queuing local changes while offline
- Pushing batched changes to the server when back online
- Pulling remote changes and applying them locally
- Detecting and resolving conflicts between local and server versions
- Retrying failed requests with configurable limits
- Delta sync — only changed fields travel over the wire

---

## Architecture

```
┌─────────────────────────────────────────────┐
│                  SyncEngine                  │  ← Main actor. Orchestrates everything.
│                                             │
│  ┌──────────────┐    ┌───────────────────┐  │
│  │  ChangeQueue │    │   LocalStore      │  │
│  │  (actor)     │    │   (actor)         │  │
│  └──────────────┘    └───────────────────┘  │
│                                             │
│  ┌──────────────┐    ┌───────────────────┐  │
│  │ NetworkClient│    │ ConflictResolver  │  │
│  │  (actor)     │    │  (Sendable)       │  │
│  └──────────────┘    └───────────────────┘  │
└─────────────────────────────────────────────┘
```

Every layer is protocol-backed. Swap in your own Core Data store, your own REST client, or your own conflict strategy without touching the engine.

---

## Installation

### Swift Package Manager

In Xcode: **File > Add Package Dependencies**

```
https://github.com/maheshnaikg1998-coder/MNSyncEngine
```

Or in `Package.swift`:

```swift
.package(url: "https://github.com/maheshnaikg1998-coder/MNSyncEngine", from: "1.0.0")
```

---

## Quick Start

```swift
import MNSyncEngine

// 1. Configure
let config = SyncConfiguration(
    baseURL: URL(string: "https://api.yourapp.com/sync")!,
    pollingInterval: 30,
    additionalHeaders: ["Authorization": "Bearer \(token)"]
)

// 2. Wire up dependencies
let store   = InMemoryLocalStore()      // swap with your Core Data store
let network = SyncNetworkClient(configuration: config)
let queue   = InMemoryChangeQueue()     // swap with SQLite-backed queue
let resolver = LatestTimestampResolver()

// 3. Create and start the engine
let engine = SyncEngine(
    configuration: config,
    localStore: store,
    networkClient: network,
    conflictResolver: resolver,
    changeQueue: queue
)

await engine.start()
```

---

## Enqueuing Local Changes

Any time the user creates, updates, or deletes something, enqueue it:

```swift
let payload = try JSONEncoder().encode(myNote)

let change = SyncChange(
    id: myNote.id,
    entityType: "Note",
    changeType: .update,
    payload: payload,
    localVersion: myNote.version
)

try await engine.enqueue(change)
```

The engine takes care of the rest — batching, retrying, and conflict resolution happen in the background.

---

## Conflict Resolution

Four built-in strategies:

```swift
// Server always wins
let resolver = ServerWinsResolver()

// Local edits are never overwritten
let resolver = ClientWinsResolver()

// Whoever edited most recently wins
let resolver = LatestTimestampResolver()

// Field-level merge — non-overlapping changes from both sides are kept
let resolver = DeltaMergeResolver()
```

For manual resolution, implement the delegate:

```swift
extension MyViewModel: SyncEngineDelegate {
    func syncEngine(_ engine: SyncEngine, requiresConflictResolution conflict: SyncConflict) async -> ConflictResolution {
        // Show UI to the user and return their choice
        return await showConflictSheet(for: conflict)
    }
}

await engine.setDelegate(myViewModel)
```

---

## Delta Sync

Instead of sending full records, compute field-level diffs:

```swift
let calculator = DeltaCalculator()

let delta = calculator.compute(
    old: previousSnapshot,
    new: updatedData,
    recordID: note.id,
    entityType: "Note"
)

// delta.changedFields contains only what changed
```

This keeps bandwidth low and makes merging cleaner on the server side.

---

## Force Sync

Trigger an immediate sync cycle at any time:

```swift
let result = await engine.syncNow()

print("Synced: \(result.syncedCount)")
print("Failed: \(result.failedCount)")
print("Conflicts: \(result.conflictCount)")
print("Duration: \(result.duration)s")
```

---

## Testing

All core components are protocol-backed, so you can inject mocks in tests:

```swift
let mockNetwork = MockSyncNetworkClient()
mockNetwork.shouldFailPush = true
mockNetwork.pushError = .networkUnavailable

let engine = SyncEngine(
    configuration: .mock(),
    localStore: InMemoryLocalStore(),
    networkClient: mockNetwork,
    conflictResolver: ServerWinsResolver(),
    changeQueue: InMemoryChangeQueue()
)
```

Run the test suite:

```bash
swift test
```

---

## Implementing Your Own Store

Conform to `LocalStoreProtocol` to plug in Core Data:

```swift
actor CoreDataLocalStore: LocalStoreProtocol {
    private let container: NSPersistentContainer

    func apply(change: SyncChange) async throws {
        let context = container.newBackgroundContext()
        try await context.perform {
            // apply change to your managed objects
        }
    }

    // implement remaining protocol methods...
}
```

---

## Project Structure

```
MNSyncEngine/
├── Sources/MNSyncEngine/
│   ├── Core/
│   │   ├── SyncEngine.swift          - Main actor, orchestrates sync cycles
│   │   ├── SyncConfiguration.swift   - Tunable parameters
│   │   └── Protocols.swift           - Storage, network, queue, resolver contracts
│   ├── Models/
│   │   ├── SyncRecord.swift          - SyncRecord protocol + SyncChange + SyncDelta
│   │   └── SyncError.swift           - Typed error enum with retryable flag
│   ├── Storage/
│   │   ├── InMemoryLocalStore.swift  - Reference store implementation
│   │   └── InMemoryChangeQueue.swift - Reference queue implementation
│   ├── Network/
│   │   ├── SyncNetworkClient.swift   - URLSession-based production client
│   │   └── MockSyncNetworkClient.swift - Controllable mock for testing
│   ├── Conflict/
│   │   ├── ConflictResolver.swift    - 4 built-in resolution strategies
│   │   └── DeltaCalculator.swift     - Field-level diff computation
│   └── Extensions/
│       └── SyncLogger.swift          - os.log-based structured logging
├── Tests/MNSyncEngineTests/
│   └── MNSyncEngineTests.swift       - 35+ unit tests
├── .github/workflows/ci.yml
└── Package.swift
```

---

## Requirements

- iOS 16+ / macOS 13+
- Swift 5.9+
- Xcode 15+

---

## License

MIT

---

Built by [Mahesh Naik](https://maheshnaikg1998-coder.github.io) — Senior iOS Engineer

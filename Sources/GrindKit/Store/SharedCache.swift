import Foundation
import OSLog
import SwiftData

/// The single cached snapshot, persisted with SwiftData in the App Group
/// container so the widget process can read what the app wrote.
///
/// The snapshot is stored as an encoded `GrindSnapshot` blob rather than
/// exploded columns — it's a denormalized read-model, not a relational store.
/// **Migration policy (§12):** on a `schemaVersion` bump the old row is simply
/// ignored (wipe-on-mismatch); there is no in-place migration to maintain.
@Model
public final class CachedSnapshot {
    public var schemaVersion: Int
    public var username: String
    public var refreshedAt: Date
    public var payload: Data

    public init(schemaVersion: Int, username: String, refreshedAt: Date, payload: Data) {
        self.schemaVersion = schemaVersion
        self.username = username
        self.refreshedAt = refreshedAt
        self.payload = payload
    }
}

/// Reads/writes the shared snapshot. Both the app and the widget create one of
/// these; SQLite's WAL coordinates the cross-process access.
public struct SharedCache: Sendable {
    public static let appGroupID = "group.com.grind.shared"
    public static let schemaVersion = 2   // bumped: added contest fields

    private static let log = Logger(subsystem: "com.grind", category: "cache")
    private let container: ModelContainer

    public init() throws {
        container = try Self.makeContainer()
    }

    /// Store URL in the App Group container, falling back to Application Support
    /// when the group isn't available (e.g. unsandboxed unit tests).
    public static func storeURL() -> URL {
        let fm = FileManager.default
        if let dir = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return dir.appending(path: "GrindCache.sqlite")
        }
        log.notice("App Group container unavailable — using Application Support fallback")
        let base = (try? fm.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )) ?? fm.temporaryDirectory
        return base.appending(path: "GrindCache.sqlite")
    }

    static func makeContainer() throws -> ModelContainer {
        let config = ModelConfiguration(url: storeURL())
        return try ModelContainer(for: CachedSnapshot.self, configurations: config)
    }

    /// Test seam: build a cache over an explicit (e.g. in-memory) container.
    public init(container: ModelContainer) {
        self.container = container
    }

    public static func inMemory() throws -> SharedCache {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return SharedCache(container: try ModelContainer(
            for: CachedSnapshot.self, configurations: config
        ))
    }

    @MainActor
    public func save(_ snapshot: GrindSnapshot) throws {
        let context = container.mainContext
        try context.delete(model: CachedSnapshot.self)
        let payload = try JSONEncoder().encode(snapshot)
        context.insert(CachedSnapshot(
            schemaVersion: Self.schemaVersion,
            username: snapshot.username,
            refreshedAt: snapshot.refreshedAt,
            payload: payload
        ))
        try context.save()
    }

    @MainActor
    public func clear() throws {
        let context = container.mainContext
        try context.delete(model: CachedSnapshot.self)
        try context.save()
    }

    /// Load the latest snapshot, ignoring rows from an older schema (wipe policy).
    public func load() throws -> GrindSnapshot? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<CachedSnapshot>(
            sortBy: [SortDescriptor(\.refreshedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        guard let row = try context.fetch(descriptor).first,
              row.schemaVersion == Self.schemaVersion else { return nil }
        return try JSONDecoder().decode(GrindSnapshot.self, from: row.payload)
    }
}

import Foundation
import SwiftData

/// Versioned schema. Updates ship as new .dmg, so a version-N+1 app opens a version-N store —
/// migration must exist from the start and NEVER destroy user data (NotebookStore's open-failure
/// recovery moves the store aside and opens EMPTY, so a botched migration silently blanks the app).
/// Add a new `SchemaVN` + `MigrationStage` here whenever the model graph changes.
public enum NotebookSchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { .init(1, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [
            Notebook.self,
            Source.self,
            Chunk.self,
            ChatSession.self,
            ChatMessage.self,
            Citation.self,
            Artifact.self,
            SectionSummary.self,
        ]
    }
}

/// V2: adds `ChatSession.updatedAt` (recency ordering) + the `Note` model (+ Notebook.notes).
public enum NotebookSchemaV2: VersionedSchema {
    public static var versionIdentifier: Schema.Version { .init(2, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [
            Notebook.self,
            Source.self,
            Chunk.self,
            ChatSession.self,
            ChatMessage.self,
            Citation.self,
            Artifact.self,
            SectionSummary.self,
            Note.self,
        ]
    }
}

/// Current schema alias — bump when a new version is introduced.
public typealias CurrentSchema = NotebookSchemaV2

public enum NotebookMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [NotebookSchemaV1.self, NotebookSchemaV2.self]
    }

    public static var stages: [MigrationStage] {
        [migrateV1toV2]
    }

    /// Custom stage: adding a non-optional `Date` with no default fails a lightweight migration,
    /// and a default constant cannot reference another attribute — so we backfill each existing
    /// session's `updatedAt` to its own `createdAt` in `didMigrate`. `Note` (new model, additive)
    /// needs no data movement.
    static let migrateV1toV2 = MigrationStage.custom(
        fromVersion: NotebookSchemaV1.self,
        toVersion: NotebookSchemaV2.self,
        willMigrate: nil,
        didMigrate: { context in
            let sessions = try context.fetch(FetchDescriptor<ChatSession>())
            for s in sessions { s.updatedAt = s.createdAt }
            try context.save()
        }
    )
}

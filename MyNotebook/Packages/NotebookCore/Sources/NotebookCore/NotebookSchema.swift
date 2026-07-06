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
    /// Only the CURRENT version is listed. V1→V2 is purely additive (`ChatSession.updatedAt` is
    /// OPTIONAL and `Note` is brand-new), so SwiftData INFERS the lightweight migration when it
    /// opens a real on-disk V1 store — no explicit stage needed. An explicit stage between V1 and
    /// V2 crashes here ("current and next model references cannot be equal") because both
    /// VersionedSchemas reflect the SAME live Swift classes and are therefore indistinguishable to
    /// SwiftData; inference is the correct and stable path for additive-only changes.
    /// `NotebookSchemaV1` is retained above for documentation + the migration fixture test.
    public static var schemas: [any VersionedSchema.Type] {
        [NotebookSchemaV2.self]
    }

    public static var stages: [MigrationStage] {
        []
    }
}

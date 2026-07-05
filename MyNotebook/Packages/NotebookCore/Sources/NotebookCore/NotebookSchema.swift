import Foundation
import SwiftData

/// Versioned schema from v1 (red-team fix). Updates ship as new .dmg, so a version-N+1 app will
/// open a version-N store — migration must exist from the start. Add a `SchemaV2` +
/// `MigrationStage` here when the model graph changes; never destroy user data on migration.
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

/// Current schema alias — bump when a new version is introduced.
public typealias CurrentSchema = NotebookSchemaV1

public enum NotebookMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [NotebookSchemaV1.self]
    }

    public static var stages: [MigrationStage] {
        // No migrations yet (v1 only). Add lightweight/custom stages as versions are added.
        []
    }
}

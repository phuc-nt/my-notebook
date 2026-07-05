import Foundation

/// Metadata harvested during extraction (web citation tags, PDF info dict, etc.).
public struct DocumentMetadata: Equatable, Sendable {
    public var title: String?
    public var author: String?
    public var publisher: String?
    public var publishedDate: String?
    public var sourceURL: String?

    public init(title: String? = nil, author: String? = nil, publisher: String? = nil,
                publishedDate: String? = nil, sourceURL: String? = nil) {
        self.title = title
        self.author = author
        self.publisher = publisher
        self.publishedDate = publishedDate
        self.sourceURL = sourceURL
    }
}

/// A logical section discovered during extraction (heading + character range into fullText).
public struct DocumentSection: Equatable, Sendable {
    public let title: String
    public let charStart: Int
    public let charEnd: Int
    public init(title: String, charStart: Int, charEnd: Int) {
        self.title = title
        self.charStart = charStart
        self.charEnd = charEnd
    }
}

/// The common output of every extractor: clean full text (the chunk-offset + citation-render
/// substrate), optional structure, and metadata. Offsets everywhere are UTF-16 code units.
public struct ExtractedDocument: Equatable, Sendable {
    public let fullText: String
    public let sections: [DocumentSection]
    public let metadata: DocumentMetadata

    public init(fullText: String, sections: [DocumentSection] = [], metadata: DocumentMetadata = .init()) {
        self.fullText = fullText
        self.sections = sections
        self.metadata = metadata
    }
}

/// Errors surfaced by extractors (mapped to VN messages by the app).
public enum IngestError: Error, Sendable, Equatable {
    case unreadableFile(reason: String)
    case emptyExtraction
    case unsupportedFormat(String)
    case ocrFailed(reason: String)
    case webFetchFailed(reason: String)
    case blockedURL(reason: String)
}

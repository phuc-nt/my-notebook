import Foundation

/// RTF → plain text via NSAttributedString's RTF importer (Foundation, zero dependencies).
/// Without this, .rtf fell through to PlainTextExtractor and ingested raw control codes as prose.
public struct RTFTextExtractor: Sendable {
    public init() {}

    public func extract(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }
        guard let attributed = try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        ) else {
            throw IngestError.unsupportedFormat("không đọc được RTF")
        }
        let text = PlainTextExtractor.normalize(attributed.string)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(
            fullText: text,
            metadata: DocumentMetadata(title: url.deletingPathExtension().lastPathComponent,
                                       sourceURL: url.absoluteString)
        )
    }
}

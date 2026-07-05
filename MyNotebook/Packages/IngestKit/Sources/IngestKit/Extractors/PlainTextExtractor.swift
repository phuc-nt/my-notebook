import Foundation

/// Extracts pasted/typed text or a plain-text file. Normalizes line endings and trims trailing
/// whitespace per line while preserving paragraph structure (blank lines) that the chunker uses.
public struct PlainTextExtractor: Sendable {
    public init() {}

    public func extract(_ raw: String, title: String? = nil) throws -> ExtractedDocument {
        let normalized = Self.normalize(raw)
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(
            fullText: normalized,
            metadata: DocumentMetadata(title: title)
        )
    }

    public func extractFile(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw IngestError.unreadableFile(reason: "không giải mã được văn bản")
        }
        return try extract(text, title: url.deletingPathExtension().lastPathComponent)
    }

    /// Normalize CRLF/CR → LF and strip trailing spaces per line (keeps blank-line paragraphs).
    static func normalize(_ s: String) -> String {
        let unified = s.replacingOccurrences(of: "\r\n", with: "\n")
                       .replacingOccurrences(of: "\r", with: "\n")
        let lines = unified.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression) }
        return lines.joined(separator: "\n")
    }
}

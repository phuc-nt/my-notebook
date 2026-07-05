import Foundation
import Compression

/// Minimal DOCX extractor. A .docx is a ZIP; we locate `word/document.xml`, inflate it (raw
/// DEFLATE via the Compression framework), and pull paragraph text from `<w:t>` runs, treating
/// `<w:p>` as paragraph breaks. Scope (per plan): paragraphs + basic structure only; tables are
/// flattened to text; legacy `.doc` is rejected. No third-party zip dependency.
public struct DocxExtractor: Sendable {
    public init() {}

    public func extract(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }

        guard let xml = try Self.inflateEntry(named: "word/document.xml", inZip: data) else {
            throw IngestError.unsupportedFormat("không tìm thấy word/document.xml (có phải .doc cũ?)")
        }
        let text = Self.paragraphsFromDocumentXML(xml)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(
            fullText: PlainTextExtractor.normalize(text),
            metadata: DocumentMetadata(title: url.deletingPathExtension().lastPathComponent,
                                       sourceURL: url.absoluteString)
        )
    }

    // MARK: - XML → text

    static func paragraphsFromDocumentXML(_ xml: String) -> String {
        // Split into paragraphs on <w:p ...> boundaries, then extract <w:t>…</w:t> text per para.
        let paras = xml.components(separatedBy: "<w:p ")
            .flatMap { $0.components(separatedBy: "<w:p>") }
        var out: [String] = []
        for para in paras {
            let runs = matches(in: para, pattern: "<w:t[^>]*>(.*?)</w:t>")
            let joined = runs.joined()
            let decoded = HTMLTextExtractor.decodeEntities(joined)
            let trimmed = decoded.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { out.append(trimmed) }
        }
        return out.joined(separator: "\n\n")
    }

    private static func matches(in text: String, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return re.matches(in: text, options: [], range: range).compactMap {
            $0.numberOfRanges > 1 ? Range($0.range(at: 1), in: text).map { String(text[$0]) } : nil
        }
    }

    // MARK: - Minimal ZIP reader (local file headers, DEFLATE + stored)

    /// Find a named entry in a ZIP archive and return its inflated bytes as a UTF-8 string.
    /// Scans local file headers (signature 0x04034b50). Supports stored (0) and deflate (8).
    static func inflateEntry(named target: String, inZip data: Data) throws -> String? {
        let bytes = [UInt8](data)
        var i = 0
        let sig: [UInt8] = [0x50, 0x4b, 0x03, 0x04]
        while i + 30 <= bytes.count {
            guard Array(bytes[i..<i+4]) == sig else {
                // Not at a local header (we only walk sequentially); bail once headers end.
                break
            }
            let method = readU16(bytes, i + 8)
            let compSize = Int(readU32(bytes, i + 18))
            let nameLen = Int(readU16(bytes, i + 26))
            let extraLen = Int(readU16(bytes, i + 28))
            let nameStart = i + 30
            guard nameStart + nameLen <= bytes.count else { break }
            let name = String(decoding: bytes[nameStart..<nameStart+nameLen], as: UTF8.self)
            let dataStart = nameStart + nameLen + extraLen
            guard dataStart + compSize <= bytes.count else { break }
            let comp = Array(bytes[dataStart..<dataStart+compSize])

            if name == target {
                if method == 0 {  // stored
                    return String(decoding: comp, as: UTF8.self)
                } else if method == 8 {  // deflate
                    if let inflated = inflate(comp) {
                        return String(decoding: inflated, as: UTF8.self)
                    }
                    throw IngestError.unreadableFile(reason: "giải nén DOCX thất bại")
                } else {
                    throw IngestError.unsupportedFormat("phương thức nén ZIP không hỗ trợ")
                }
            }
            i = dataStart + compSize
        }
        return nil
    }

    private static func readU16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o+1]) << 8)
    }
    private static func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o+1]) << 8) | (UInt32(b[o+2]) << 16) | (UInt32(b[o+3]) << 24)
    }

    /// Raw DEFLATE inflate via the Compression framework.
    static func inflate(_ input: [UInt8]) -> [UInt8]? {
        guard !input.isEmpty else { return [] }
        let dstCapacity = max(input.count * 8, 64 * 1024)
        var dst = [UInt8](repeating: 0, count: dstCapacity)
        let written = input.withUnsafeBufferPointer { src -> Int in
            dst.withUnsafeMutableBufferPointer { d in
                compression_decode_buffer(d.baseAddress!, dstCapacity,
                                          src.baseAddress!, input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        // COMPRESSION_ZLIB expects a zlib header; raw DEFLATE from ZIP has none. If decode fails
        // (0) or truncates, retry by prepending nothing is impossible — instead grow buffer once.
        if written > 0 && written < dstCapacity { return Array(dst[0..<written]) }
        if written == dstCapacity {
            // Output likely truncated; retry with a much larger buffer.
            let big = dstCapacity * 8
            var dst2 = [UInt8](repeating: 0, count: big)
            let w2 = input.withUnsafeBufferPointer { src in
                dst2.withUnsafeMutableBufferPointer { d in
                    compression_decode_buffer(d.baseAddress!, big, src.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
                }
            }
            return w2 > 0 ? Array(dst2[0..<w2]) : nil
        }
        return nil
    }
}

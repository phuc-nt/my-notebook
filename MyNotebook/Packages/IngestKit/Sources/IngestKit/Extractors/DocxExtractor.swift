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

    // MARK: - ZIP reader via central directory (authoritative sizes)

    /// Find a named entry and return its inflated UTF-8 string. Parses the End-Of-Central-
    /// Directory record then the central directory, which carries authoritative compressed sizes
    /// and local-header offsets — sidestepping data-descriptor (bit-3) entries and non-contiguous
    /// ordering that a sequential local-header walk mishandles. ZIP64 is not handled (document.xml
    /// is far below 4 GB); such archives return nil rather than mis-slicing.
    static func inflateEntry(named target: String, inZip data: Data) throws -> String? {
        let bytes = [UInt8](data)
        guard let eocd = findEOCD(bytes) else { return nil }
        var cd = Int(readU32(bytes, eocd + 16))          // central directory offset
        let entries = Int(readU16(bytes, eocd + 10))
        let cdSig: [UInt8] = [0x50, 0x4b, 0x01, 0x02]    // central dir header

        for _ in 0..<entries {
            guard cd + 46 <= bytes.count, Array(bytes[cd..<cd+4]) == cdSig else { break }
            let method = readU16(bytes, cd + 10)
            let compSize = Int(readU32(bytes, cd + 20))
            let nameLen = Int(readU16(bytes, cd + 28))
            let extraLen = Int(readU16(bytes, cd + 30))
            let commentLen = Int(readU16(bytes, cd + 32))
            let localOffset = Int(readU32(bytes, cd + 42))
            let nameStart = cd + 46
            guard nameStart + nameLen <= bytes.count else { break }
            let name = String(decoding: bytes[nameStart..<nameStart+nameLen], as: UTF8.self)

            if name == target {
                return try readLocalEntry(bytes, at: localOffset, method: method, compSize: compSize)
            }
            cd = nameStart + nameLen + extraLen + commentLen
        }
        return nil
    }

    /// Read + decompress a payload given the central-directory's authoritative size, but using the
    /// LOCAL header's own name/extra lengths to locate the data start (local extra can differ).
    private static func readLocalEntry(_ bytes: [UInt8], at localOffset: Int, method: UInt16, compSize: Int) throws -> String {
        let lhSig: [UInt8] = [0x50, 0x4b, 0x03, 0x04]
        guard localOffset + 30 <= bytes.count, Array(bytes[localOffset..<localOffset+4]) == lhSig else {
            throw IngestError.unreadableFile(reason: "ZIP local header hỏng")
        }
        let nameLen = Int(readU16(bytes, localOffset + 26))
        let extraLen = Int(readU16(bytes, localOffset + 28))
        let dataStart = localOffset + 30 + nameLen + extraLen
        guard dataStart + compSize <= bytes.count else {
            throw IngestError.unreadableFile(reason: "ZIP dữ liệu vượt kích thước")
        }
        let comp = Array(bytes[dataStart..<dataStart+compSize])
        switch method {
        case 0:  // stored
            return String(decoding: comp, as: UTF8.self)
        case 8:  // deflate
            guard let inflated = inflate(comp) else {
                throw IngestError.unreadableFile(reason: "giải nén DOCX thất bại")
            }
            return String(decoding: inflated, as: UTF8.self)
        default:
            throw IngestError.unsupportedFormat("phương thức nén ZIP không hỗ trợ")
        }
    }

    /// Locate the EOCD record (signature 0x06054b50) by scanning backward from the end (the
    /// trailing comment is at most 64 KB, so bound the search).
    private static func findEOCD(_ bytes: [UInt8]) -> Int? {
        let sig: [UInt8] = [0x50, 0x4b, 0x05, 0x06]
        guard bytes.count >= 22 else { return nil }
        let minPos = max(0, bytes.count - 22 - 65_536)
        var i = bytes.count - 22
        while i >= minPos {
            if Array(bytes[i..<i+4]) == sig { return i }
            i -= 1
        }
        return nil
    }

    private static func readU16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o+1]) << 8)
    }
    private static func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o+1]) << 8) | (UInt32(b[o+2]) << 16) | (UInt32(b[o+3]) << 24)
    }

    /// Max inflated size we'll accept (zip-bomb guard). document.xml is realistically < ~64 MB.
    private static let maxInflatedBytes = 256 * 1024 * 1024

    /// Raw DEFLATE inflate via the Compression framework. Grows the output buffer (doubling) until
    /// the decode no longer fills it exactly — a full buffer means output was truncated, so we
    /// retry larger — up to `maxInflatedBytes`, then give up rather than return truncated data.
    static func inflate(_ input: [UInt8]) -> [UInt8]? {
        guard !input.isEmpty else { return [] }
        var capacity = max(input.count * 8, 64 * 1024)
        while capacity <= maxInflatedBytes {
            var dst = [UInt8](repeating: 0, count: capacity)
            let written = input.withUnsafeBufferPointer { src -> Int in
                dst.withUnsafeMutableBufferPointer { d in
                    compression_decode_buffer(d.baseAddress!, capacity,
                                              src.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
                }
            }
            if written <= 0 { return nil }               // decode error
            if written < capacity { return Array(dst[0..<written]) }  // fit → complete
            capacity *= 2                                 // filled exactly → likely truncated, grow
        }
        return nil  // exceeded zip-bomb cap
    }
}

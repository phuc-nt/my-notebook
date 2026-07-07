import Foundation
import Compression

/// OOXML (docx/pptx/xlsx) zip reader — Compression framework, zero dependencies.
/// Parses the central directory ONCE into a name→entry map (docx needed one entry; a deck needs
/// dozens — per-call re-parsing would copy the archive and walk the directory each time, GBs of
/// transient allocations on a big file). Provides entry LISTING (needed to discover slides/
/// sheets/rels) and per-entry inflation. STORED + DEFLATE supported; ZIP64 not (returns nil).
struct OOXMLArchive {
    private struct Entry { let localOffset: Int; let method: UInt16; let compSize: Int }
    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]

    /// All entry names (for discovery, e.g. `ppt/slides/slideN.xml`).
    var entryNames: [String] { Array(entries.keys) }

    init?(data: Data) {
        self.bytes = [UInt8](data)
        guard let eocd = Self.findEOCD(bytes) else { return nil }
        var cd = Int(Self.readU32(bytes, eocd + 16))
        let count = Int(Self.readU16(bytes, eocd + 10))
        let cdSig: [UInt8] = [0x50, 0x4b, 0x01, 0x02]
        for _ in 0..<count {
            guard cd + 46 <= bytes.count, Array(bytes[cd..<cd+4]) == cdSig else { break }
            let method = Self.readU16(bytes, cd + 10)
            let compSize = Int(Self.readU32(bytes, cd + 20))
            let nameLen = Int(Self.readU16(bytes, cd + 28))
            let extraLen = Int(Self.readU16(bytes, cd + 30))
            let commentLen = Int(Self.readU16(bytes, cd + 32))
            let localOffset = Int(Self.readU32(bytes, cd + 42))
            let nameStart = cd + 46
            guard nameStart + nameLen <= bytes.count else { break }
            let name = String(decoding: bytes[nameStart..<nameStart+nameLen], as: UTF8.self)
            entries[name] = Entry(localOffset: localOffset, method: method, compSize: compSize)
            cd = nameStart + nameLen + extraLen + commentLen
        }
        if entries.isEmpty { return nil }
    }

    /// Inflate a named entry to UTF-8 text; nil if absent.
    func text(named name: String) throws -> String? {
        guard let e = entries[name] else { return nil }
        let lhSig: [UInt8] = [0x50, 0x4b, 0x03, 0x04]
        guard e.localOffset + 30 <= bytes.count,
              Array(bytes[e.localOffset..<e.localOffset+4]) == lhSig else {
            throw IngestError.unreadableFile(reason: "ZIP local header hỏng")
        }
        let nameLen = Int(Self.readU16(bytes, e.localOffset + 26))
        let extraLen = Int(Self.readU16(bytes, e.localOffset + 28))
        let dataStart = e.localOffset + 30 + nameLen + extraLen
        guard dataStart + e.compSize <= bytes.count else {
            throw IngestError.unreadableFile(reason: "ZIP dữ liệu vượt kích thước")
        }
        let comp = Array(bytes[dataStart..<dataStart+e.compSize])
        switch e.method {
        case 0: return String(decoding: comp, as: UTF8.self)
        case 8:
            guard let inflated = Self.inflate(comp) else {
                throw IngestError.unreadableFile(reason: "giải nén OOXML thất bại")
            }
            return String(decoding: inflated, as: UTF8.self)
        default:
            throw IngestError.unsupportedFormat("phương thức nén ZIP không hỗ trợ")
        }
    }

    // MARK: - zip primitives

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

    static func readU16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o+1]) << 8)
    }
    static func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o+1]) << 8) | (UInt32(b[o+2]) << 16) | (UInt32(b[o+3]) << 24)
    }

    private static let maxInflatedBytes = 256 * 1024 * 1024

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
            if written <= 0 { return nil }
            if written < capacity { return Array(dst[0..<written]) }
            capacity *= 2
        }
        return nil
    }

    // MARK: - OOXML rels (shared by pptx order + xlsx sheet-name mapping)

    /// Parse a .rels file into rId → Target map (e.g. "rId3" → "slides/slide1.xml").
    static func relationships(fromRelsXML xml: String) -> [String: String] {
        var map: [String: String] = [:]
        for m in matches(in: xml, pattern: #"<Relationship[^>]*Id="([^"]+)"[^>]*Target="([^"]+)""#, groups: 2) {
            map[m[0]] = m[1]
        }
        // Attribute order can be reversed (Target before Id).
        for m in matches(in: xml, pattern: #"<Relationship[^>]*Target="([^"]+)"[^>]*Id="([^"]+)""#, groups: 2) {
            if map[m[1]] == nil { map[m[1]] = m[0] }
        }
        return map
    }

    /// Regex helper returning grouped matches.
    static func matches(in text: String, pattern: String, groups: Int) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (1...groups).map { g in
                m.range(at: g).location != NSNotFound ? ns.substring(with: m.range(at: g)) : ""
            }
        }
    }
}

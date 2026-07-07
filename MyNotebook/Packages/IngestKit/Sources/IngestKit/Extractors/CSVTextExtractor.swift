import Foundation

/// CSV/TSV → retrieval-friendly text: one line per row as "Header1: v1; Header2: v2 …" so
/// BM25/dense retrieval matches row values WITH header context (raw comma soup retrieves poorly).
///
/// - Delimiter sniffing: `,` vs `;` vs tab (VN Excel exports often use `;`).
/// - Encoding: UTF-8 (BOM-aware) → windows-1258 (VN Excel) → windows-1252 — NEVER bare latin1,
///   which "succeeds" on any bytes and silently mangles VN diacritics (red team).
/// - RFC-4180-ish: quoted fields ("" escapes), newlines inside quotes.
/// - Row cap 5,000 (VN error beyond).
public struct CSVTextExtractor: Sendable {
    public init() {}

    public static let maxRows = 5_000

    public func extract(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }
        guard let raw = Self.decode(data) else {
            throw IngestError.unsupportedFormat("không nhận diện được bảng mã (thử lưu lại dạng UTF-8)")
        }
        let delimiter = Self.sniffDelimiter(raw)
        let rows = Self.parse(raw, delimiter: delimiter)
        guard rows.count > 1, let header = rows.first, !header.isEmpty else {
            throw IngestError.emptyExtraction
        }
        guard rows.count - 1 <= Self.maxRows else {
            throw IngestError.unsupportedFormat("bảng quá lớn (\(rows.count - 1) dòng, tối đa \(Self.maxRows))")
        }
        var lines: [String] = []
        for row in rows.dropFirst() {
            let cells = zip(header, row).compactMap { h, v -> String? in
                let value = v.trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : "\(h.trimmingCharacters(in: .whitespaces)): \(value)"
            }
            if !cells.isEmpty { lines.append(cells.joined(separator: "; ")) }
        }
        guard !lines.isEmpty else { throw IngestError.emptyExtraction }
        return ExtractedDocument(
            fullText: PlainTextExtractor.normalize(lines.joined(separator: "\n")),
            metadata: DocumentMetadata(title: url.deletingPathExtension().lastPathComponent,
                                       sourceURL: url.absoluteString)
        )
    }

    /// UTF-8 (strict, BOM-aware) → CP1258 → CP1252. Bare latin1 never fails and corrupts VN text.
    static func decode(_ data: Data) -> String? {
        var d = data
        if d.starts(with: [0xEF, 0xBB, 0xBF]) { d = d.dropFirst(3) }   // UTF-8 BOM
        if let s = String(data: d, encoding: .utf8) { return s }
        let cp1258 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsVietnamese.rawValue))
        if let s = String(data: d, encoding: String.Encoding(rawValue: cp1258)) {
            // CP1258 uses base+combining marks for VN letters — precompose so retrieval/folding
            // sees canonical Vietnamese.
            return s.precomposedStringWithCanonicalMapping
        }
        return String(data: d, encoding: .windowsCP1252)
    }

    /// Count candidate delimiters on the first non-empty line (outside quotes).
    static func sniffDelimiter(_ text: String) -> Character {
        // split on ANY newline grapheme (code review: "\r\n" is ONE Character — splitting on
        // "\n" made the "first line" of every CRLF Excel file the WHOLE file, letting body
        // prose out-vote the header's delimiter).
        guard let first = text.split(whereSeparator: \.isNewline)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return "," }
        var counts: [Character: Int] = [",": 0, ";": 0, "\t": 0]
        var inQuotes = false
        for ch in first {
            if ch == "\"" { inQuotes.toggle() }
            else if !inQuotes, counts.keys.contains(ch) { counts[ch]! += 1 }
        }
        return counts.max(by: { $0.value < $1.value })!.value > 0
            ? counts.max(by: { $0.value < $1.value })!.key : ","
    }

    /// Minimal RFC-4180 parser: quoted fields, "" escape, newlines inside quotes.
    static func parse(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var i = text.startIndex
        while i < text.endIndex {
            let ch = text[i]
            if inQuotes {
                if ch == "\"" {
                    let next = text.index(after: i)
                    if next < text.endIndex && text[next] == "\"" { field.append("\""); i = next }
                    else { inQuotes = false }
                } else { field.append(ch) }
            } else {
                switch ch {
                case "\"": inQuotes = true
                case delimiter: row.append(field); field = ""
                case "\n", "\r\n", "\r":   // \r alone = classic-Mac line ending — still a row end
                    row.append(field); field = ""; rows.append(row); row = []
                default: field.append(ch)
                }
            }
            i = text.index(after: i)
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { !$0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }
}

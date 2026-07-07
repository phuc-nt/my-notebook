import Foundation

/// XLSX → retrieval-friendly text. Sheet NAMES bind by r:id via xl/workbook.xml +
/// xl/_rels/workbook.xml.rels (file numbering ≠ workbook order after user reorders — labeling by
/// position silently mis-names sheets). Strings resolve from the shared-strings table AND inline
/// (`t="inlineStr"`); cells align to columns by their `r="A1"` reference (empty cells are omitted
/// from the XML — positional emit would shift values under wrong headers). Formulas emit their
/// cached <v> value, never formula text. Row cap 5,000/sheet.
public struct XlsxExtractor: Sendable {
    public init() {}

    public static let maxRowsPerSheet = 5_000

    public func extract(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }
        guard let zip = OOXMLArchive(data: data) else {
            throw IngestError.unsupportedFormat("không đọc được XLSX (zip hỏng?)")
        }

        let shared = try Self.sharedStrings(zip)
        let sheets = try Self.orderedSheets(zip)
        guard !sheets.isEmpty else { throw IngestError.unsupportedFormat("không tìm thấy bảng nào") }

        var parts: [String] = []
        for (name, path) in sheets {
            guard let xml = try zip.text(named: path) else { continue }
            let rows = Self.rows(fromSheetXML: xml, shared: shared)
            guard rows.count > 1 else { continue }
            guard rows.count - 1 <= Self.maxRowsPerSheet else {
                throw IngestError.unsupportedFormat("bảng '\(name)' quá lớn (tối đa \(Self.maxRowsPerSheet) dòng)")
            }
            // Header: dense col→name map from the first row's (columnIndex, value) cells —
            // sparse-safe (a blank header cell simply has no entry).
            var headerByCol: [Int: String] = [:]
            for (col, val) in rows[0] where !val.isEmpty { headerByCol[col] = val }
            var lines = ["— Bảng: \(name) —"]
            for row in rows.dropFirst() {
                let cells = row.compactMap { (col, val) -> String? in
                    guard let h = headerByCol[col], !val.isEmpty else { return nil }
                    return "\(h): \(val)"
                }
                if !cells.isEmpty { lines.append(cells.joined(separator: "; ")) }
            }
            if lines.count > 1 { parts.append(lines.joined(separator: "\n")) }
        }
        let text = PlainTextExtractor.normalize(parts.joined(separator: "\n\n"))
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(
            fullText: text,
            metadata: DocumentMetadata(title: url.deletingPathExtension().lastPathComponent,
                                       sourceURL: url.absoluteString))
    }

    /// (displayName, entryPath) in workbook order via rels.
    static func orderedSheets(_ zip: OOXMLArchive) throws -> [(String, String)] {
        guard let wb = try zip.text(named: "xl/workbook.xml") else { return [] }
        let relsXML = (try? zip.text(named: "xl/_rels/workbook.xml.rels")) ?? nil
        let rels = relsXML.map(OOXMLArchive.relationships(fromRelsXML:)) ?? [:]
        // <sheet name="..." sheetId="..." r:id="rIdN"/> — attribute order varies.
        var out: [(String, String)] = []
        let sheetTags = OOXMLArchive.matches(in: wb, pattern: #"(<sheet [^>]*/?>)"#, groups: 1).map { $0[0] }
        for tag in sheetTags {
            let name = OOXMLArchive.matches(in: tag, pattern: #"name="([^"]*)""#, groups: 1).first?[0] ?? "Sheet"
            let rid = OOXMLArchive.matches(in: tag, pattern: #"r:id="([^"]*)""#, groups: 1).first?[0]
            if let rid, let target = rels[rid] {
                let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
                out.append((HTMLTextExtractor.decodeEntities(name), path))
            }
        }
        if out.isEmpty {
            // Fallback: numeric sheet files, positional names.
            let files = zip.entryNames.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }
                .sorted()
            out = files.enumerated().map { ("Sheet \($0.offset + 1)", $0.element) }
        }
        return out
    }

    static func sharedStrings(_ zip: OOXMLArchive) throws -> [String] {
        guard let xml = try zip.text(named: "xl/sharedStrings.xml") else { return [] }
        // Each <si> may contain one <t> or multiple runs — join all <t> inside each <si>.
        return OOXMLArchive.matches(in: xml, pattern: "<si>(.*?)</si>", groups: 1).map { si in
            OOXMLArchive.matches(in: si[0], pattern: "<t[^>]*>(.*?)</t>", groups: 1)
                .map { HTMLTextExtractor.decodeEntities($0[0]) }.joined()
        }
    }

    /// Rows as [(columnIndex, value)] — column from the cell's r="A1" ref (sparse-safe).
    static func rows(fromSheetXML xml: String, shared: [String]) -> [[(Int, String)]] {
        var result: [[(Int, String)]] = []
        for rowMatch in OOXMLArchive.matches(in: xml, pattern: "<row[^>]*>(.*?)</row>", groups: 1) {
            var cells: [(Int, String)] = []
            for cellTag in OOXMLArchive.matches(in: rowMatch[0], pattern: #"(<c [^>]*(?:/>|>.*?</c>))"#, groups: 1) {
                let c = cellTag[0]
                guard let ref = OOXMLArchive.matches(in: c, pattern: #"r="([A-Z]+)\d+""#, groups: 1).first?[0] else { continue }
                let col = Self.columnIndex(ref)
                let type = OOXMLArchive.matches(in: c, pattern: #"t="([^"]*)""#, groups: 1).first?[0]
                var value = ""
                if type == "inlineStr" {
                    value = OOXMLArchive.matches(in: c, pattern: "<t[^>]*>(.*?)</t>", groups: 1)
                        .map { HTMLTextExtractor.decodeEntities($0[0]) }.joined()
                } else if let v = OOXMLArchive.matches(in: c, pattern: "<v>(.*?)</v>", groups: 1).first?[0] {
                    if type == "s", let idx = Int(v), idx >= 0, idx < shared.count {
                        value = shared[idx]
                    } else {
                        value = HTMLTextExtractor.decodeEntities(v)   // number / cached formula value
                    }
                }
                cells.append((col, value))
            }
            if !cells.isEmpty { result.append(cells) }
        }
        return result
    }

    /// "A"→0, "B"→1, …, "AA"→26.
    static func columnIndex(_ letters: String) -> Int {
        letters.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value - 64) } - 1
    }
}

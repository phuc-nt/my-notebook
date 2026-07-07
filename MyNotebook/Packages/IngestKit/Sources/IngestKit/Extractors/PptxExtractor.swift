import Foundation

/// PPTX → text. Slide ORDER comes from the rels graph (`ppt/presentation.xml` <p:sldIdLst> +
/// `ppt/_rels/presentation.xml.rels`) — file numbering (slideN.xml) is NOT authoritative after a
/// user reorders/deletes in PowerPoint; numeric sort is the fallback only when rels are missing.
/// Each slide emits "— Trang chiếu N —" + its <a:t> runs; speaker notes appended as "Ghi chú:".
public struct PptxExtractor: Sendable {
    public init() {}

    public func extract(at url: URL) throws -> ExtractedDocument {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw IngestError.unreadableFile(reason: "\(error)") }
        guard let zip = OOXMLArchive(data: data) else {
            throw IngestError.unsupportedFormat("không đọc được PPTX (zip hỏng?)")
        }

        let slidePaths = try Self.orderedSlidePaths(zip)
        guard !slidePaths.isEmpty else {
            throw IngestError.unsupportedFormat("không tìm thấy trang chiếu nào")
        }

        var parts: [String] = []
        for (idx, path) in slidePaths.enumerated() {
            guard let xml = try zip.text(named: path) else { continue }
            let body = Self.drawingText(xml)
            var piece = "— Trang chiếu \(idx + 1) —\n\(body)"
            // Notes: ppt/slides/slideN.xml → ppt/notesSlides via the slide's own rels.
            if let notes = try Self.notesText(forSlide: path, in: zip), !notes.isEmpty {
                piece += "\nGhi chú: \(notes)"
            }
            parts.append(piece)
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

    /// Authoritative slide order: sldIdLst r:id sequence → rels → slide paths. Fallback: numeric
    /// sort of ppt/slides/slideN.xml entries.
    static func orderedSlidePaths(_ zip: OOXMLArchive) throws -> [String] {
        if let pres = try zip.text(named: "ppt/presentation.xml"),
           let relsXML = try zip.text(named: "ppt/_rels/presentation.xml.rels") {
            let rels = OOXMLArchive.relationships(fromRelsXML: relsXML)
            let ids = OOXMLArchive.matches(in: pres, pattern: #"<p:sldId[^>]*r:id="([^"]+)""#, groups: 1)
                .map { $0[0] }
            let paths = ids.compactMap { rels[$0] }.map { t in
                t.hasPrefix("/") ? String(t.dropFirst()) : "ppt/" + t
            }
            if !paths.isEmpty { return paths }
        }
        // Fallback: numeric file order.
        return zip.entryNames
            .filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
            .sorted { a, b in (Self.slideNumber(a) ?? 0) < (Self.slideNumber(b) ?? 0) }
    }

    static func slideNumber(_ path: String) -> Int? {
        Int(path.replacingOccurrences(of: "ppt/slides/slide", with: "")
            .replacingOccurrences(of: ".xml", with: ""))
    }

    /// Pull DrawingML text runs (<a:t>…</a:t>).
    static func drawingText(_ xml: String) -> String {
        OOXMLArchive.matches(in: xml, pattern: "<a:t[^>]*>(.*?)</a:t>", groups: 1)
            .map { HTMLTextExtractor.decodeEntities($0[0]) }
            .joined(separator: " ")
    }

    /// Speaker notes via the slide's rels (ppt/slides/_rels/slideN.xml.rels → ../notesSlides/…).
    static func notesText(forSlide slidePath: String, in zip: OOXMLArchive) throws -> String? {
        let file = slidePath.split(separator: "/").last.map(String.init) ?? slidePath
        guard let relsXML = try zip.text(named: "ppt/slides/_rels/\(file).rels") else { return nil }
        let rels = OOXMLArchive.relationships(fromRelsXML: relsXML)
        guard let notesTarget = rels.values.first(where: { $0.contains("notesSlide") }) else { return nil }
        let path = notesTarget.replacingOccurrences(of: "../", with: "ppt/")
        guard let xml = try zip.text(named: path) else { return nil }
        return Self.drawingText(xml)
    }
}

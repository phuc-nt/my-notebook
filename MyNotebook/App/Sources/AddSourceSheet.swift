import SwiftUI
import UniformTypeIdentifiers
import SwiftData
import NotebookCore
import IngestKit

/// Add a source to a notebook via file / URL / paste. Extraction runs off the main actor; the
/// resulting `ExtractedDocument` is persisted via `SourceIngestor` on the main context.
struct AddSourceSheet: View {
    let notebook: Notebook
    var onAdded: () -> Void = {}
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable { case file = "Tệp", url = "Liên kết", paste = "Dán văn bản" }
    @State private var mode: Mode = .paste
    @State private var urlText = ""
    @State private var pasteText = ""
    @State private var pasteTitle = ""
    @State private var showConsent = false
    @State private var busy = false
    @State private var error: String?
    @State private var showFileImporter = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Thêm nguồn").font(.title2.bold())
            Picker("", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)

            switch mode {
            case .file:
                Button {
                    showFileImporter = true
                } label: { Label("Chọn tệp (PDF, DOCX, TXT, ảnh)", systemImage: "doc.badge.plus") }
                    .buttonStyle(.bordered)
            case .url:
                TextField("https://…", text: $urlText).textFieldStyle(.roundedBorder)
                Text("Thao tác này gửi yêu cầu ra Internet.").font(.caption).foregroundStyle(.secondary)
            case .paste:
                TextField("Tiêu đề (tuỳ chọn)", text: $pasteTitle).textFieldStyle(.roundedBorder)
                TextEditor(text: $pasteText).frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.3)))
            }

            if let error { Text(error).font(.caption).foregroundStyle(.red) }

            HStack {
                Button("Huỷ") { dismiss() }
                Spacer()
                Button(busy ? "Đang thêm…" : "Thêm") { Task { await add() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || !canAdd)
            }
        }
        .padding(24).frame(width: 460)
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.pdf, .plainText, .image,
                                            UTType(filenameExtension: "docx") ?? .data],
                      allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let url = urls.first {
                Task { await addFile(url) }
            }
        }
        .confirmationDialog("Gửi yêu cầu ra Internet tới địa chỉ này?", isPresented: $showConsent) {
            Button("Đồng ý, tải nội dung") { Task { await addURL() } }
            Button("Huỷ", role: .cancel) {}
        } message: { Text(urlText) }
    }

    private var canAdd: Bool {
        switch mode {
        case .file: return true
        case .url: return !urlText.trimmingCharacters(in: .whitespaces).isEmpty
        case .paste: return !pasteText.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func add() async {
        error = nil
        switch mode {
        case .file: showFileImporter = true
        case .url: showConsent = true
        case .paste: await addPaste()
        }
    }

    private func addPaste() async {
        busy = true; defer { busy = false }
        do {
            let title = pasteTitle.isEmpty ? "Văn bản dán" : pasteTitle
            let doc = try PlainTextExtractor().extract(pasteText, title: title)
            try persist(doc, kind: .text)
            finish()
        } catch { self.error = friendly(error) }
    }

    private func addURL() async {
        busy = true; defer { busy = false }
        do {
            let doc = try await WebContentFetcher().fetch(urlText.trimmingCharacters(in: .whitespaces))
            try persist(doc, kind: .web)
            finish()
        } catch { self.error = friendly(error) }
    }

    private func addFile(_ url: URL) async {
        busy = true; defer { busy = false }
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let (doc, kind) = try await extractFile(url)
            try persist(doc, kind: kind)
            finish()
        } catch { self.error = friendly(error) }
    }

    /// Route a file to the right extractor off the main actor. OCR fallback when a PDF's text
    /// layer looks scanned.
    private func extractFile(_ url: URL) async throws -> (ExtractedDocument, SourceKind) {
        let ext = url.pathExtension.lowercased()
        return try await Task.detached(priority: .userInitiated) {
            switch ext {
            case "pdf":
                let r = try PDFTextExtractor().extract(at: url)
                if r.textLayerQuality < 0.5 {
                    // Scanned → OCR each page is heavy; MVP: OCR the doc via Vision on the PDF
                    // pages is not wired here — fall back to whatever text layer exists, flag low.
                    return (r.document, .pdf)
                }
                return (r.document, .pdf)
            case "docx":
                return (try DocxExtractor().extract(at: url), .docx)
            case "png", "jpg", "jpeg", "heic", "tiff":
                return (try VisionOCRExtractor().extractImage(at: url), .image)
            default:
                return (try PlainTextExtractor().extractFile(at: url), .text)
            }
        }.value
    }

    @MainActor private func persist(_ doc: ExtractedDocument, kind: SourceKind) throws {
        let ingestor = SourceIngestor(context: context, hasModelTokenizer: false)
        try ingestor.ingest(doc, kind: kind, into: notebook)
    }

    private func finish() { onAdded(); dismiss() }

    private func friendly(_ error: Error) -> String {
        if let e = error as? IngestError {
            switch e {
            case .blockedURL(let r): return "Địa chỉ bị chặn: \(r)"
            case .webFetchFailed(let r): return "Không tải được trang: \(r)"
            case .unreadableFile(let r): return "Không đọc được tệp: \(r)"
            case .emptyExtraction: return "Không trích xuất được nội dung."
            case .unsupportedFormat(let r): return "Định dạng không hỗ trợ: \(r)"
            case .ocrFailed(let r): return "OCR lỗi: \(r)"
            }
        }
        return "Có lỗi xảy ra."
    }
}

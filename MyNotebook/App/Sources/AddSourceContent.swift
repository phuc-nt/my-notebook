import SwiftUI
import UniformTypeIdentifiers
import SwiftData
import NotebookCore
import IngestKit

/// The add-a-source form (file / URL / paste) as an EMBEDDABLE content view — usable both as a
/// modal sheet (SourceListView) and inline as an onboarding wizard step. Layout-agnostic: it owns
/// no dismiss and no fixed frame. Completion/cancel flow through callbacks so the host decides
/// what "done" means (dismiss the sheet, or advance the wizard). Extraction runs off the main
/// actor; the resulting `ExtractedDocument` is persisted via `SourceIngestor` on the main context.
struct AddSourceContent: View {
    let notebook: Notebook
    /// Called after a source is successfully added.
    var onFinish: () -> Void = {}
    /// Called when the user cancels. `nil` hides the Cancel affordance (e.g. embedded in a wizard
    /// step that has its own navigation).
    var onCancel: (() -> Void)?

    @Environment(\.modelContext) private var context

    private enum Mode: String, CaseIterable { case file = "Tệp", url = "Liên kết", paste = "Dán văn bản" }
    @State private var mode: Mode = .paste
    @State private var urlText = ""
    @State private var pasteText = ""
    @State private var pasteTitle = ""
    @State private var showConsent = false
    @State private var busy = false
    @State private var ocrProgress: String?
    @State private var error: String?
    @State private var showFileImporter = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)

            switch mode {
            case .file:
                Button {
                    showFileImporter = true
                } label: { Label("Chọn tệp (PDF, Word, PowerPoint, Excel, CSV, RTF, Markdown, TXT, ảnh)", systemImage: "doc.badge.plus") }
                    .buttonStyle(.bordered)
            case .url:
                TextField("https://…", text: $urlText).textFieldStyle(.roundedBorder)
                Text("Thao tác này gửi yêu cầu ra Internet.").font(.caption).foregroundStyle(.secondary)
            case .paste:
                TextField("Tiêu đề (tuỳ chọn)", text: $pasteTitle).textFieldStyle(.roundedBorder)
                TextEditor(text: $pasteText).frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.3)))
            }

            if let ocrProgress { 
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(ocrProgress).font(.caption) }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }

            HStack {
                if let onCancel { Button("Huỷ") { onCancel() } }
                Spacer()
                Button(busy ? "Đang thêm…" : "Thêm") { Task { await add() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || !canAdd)
            }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.pdf, .plainText, .image,
                                            .commaSeparatedText, .tabSeparatedText, .rtf,
                                            UTType(filenameExtension: "md") ?? .plainText,
                                            UTType(filenameExtension: "docx") ?? .data,
                                            UTType(filenameExtension: "pptx") ?? .data,
                                            UTType(filenameExtension: "xlsx") ?? .data],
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
            onFinish()
        } catch { self.error = friendly(error) }
    }

    private func addURL() async {
        busy = true; defer { busy = false }
        do {
            let doc = try await WebContentFetcher().fetch(urlText.trimmingCharacters(in: .whitespaces))
            try persist(doc, kind: .web)
            onFinish()
        } catch { self.error = friendly(error) }
    }

    private func addFile(_ url: URL) async {
        busy = true
        // Clear BOTH on every exit (code review HIGH): a throw mid-OCR left the progress line
        // stuck forever; a straggler onPage hop could also repaint after the success reset.
        defer { busy = false; ocrProgress = nil }
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer { if needsAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let (doc, kind) = try await extractFile(url)
            try persist(doc, kind: kind)
            onFinish()
        } catch { self.error = friendly(error) }
    }

    /// Route a file to the right extractor off the main actor. OCR fallback when a PDF's text
    /// layer looks scanned.
    private func extractFile(_ url: URL) async throws -> (ExtractedDocument, SourceKind) {
        let ext = url.pathExtension.lowercased()
        return try await Task.detached(priority: .userInitiated) {
            switch ext {
            case "pdf":
                // Per-page smart extraction: pages with an empty/garbage/VN-mojibake text layer
                // are OCR'd (Vision, VN configured); healthy pages keep the fast text-layer path.
                let r = try PDFTextExtractor().extractSmart(at: url, onPage: { done, total in
                    Task { @MainActor in ocrProgress = "Đang OCR trang \(done)/\(total)…" }
                })
                return (r.document, .pdf)
            case "docx":
                return (try DocxExtractor().extract(at: url), .docx)
            case "rtf":
                return (try RTFTextExtractor().extract(at: url), .text)
            case "csv", "tsv":
                return (try CSVTextExtractor().extract(at: url), .text)
            case "pptx":
                return (try PptxExtractor().extract(at: url), .slides)
            case "xlsx":
                return (try XlsxExtractor().extract(at: url), .sheet)
            case "md", "markdown":
                // Raw markdown reads fine for the LLM — route as text (title from filename).
                return (try PlainTextExtractor().extractFile(at: url), .text)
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

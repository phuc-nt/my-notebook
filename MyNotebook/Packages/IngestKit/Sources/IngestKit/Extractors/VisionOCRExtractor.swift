import Foundation
#if canImport(Vision)
import Vision
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// OCR via Vision (`VNRecognizeTextRequest`) for scanned PDFs and images. Recognition languages
/// include Vietnamese + English. Used when a PDF's text layer is empty/garbage, or for image
/// sources directly.
public struct VisionOCRExtractor: Sendable {
    public let recognitionLanguages: [String]
    public init(recognitionLanguages: [String] = ["vi-VN", "en-US"]) {
        self.recognitionLanguages = recognitionLanguages
    }

    /// OCR a single CGImage → text.
    public func recognize(cgImage: CGImage) throws -> String {
        #if canImport(Vision)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = recognitionLanguages

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw IngestError.ocrFailed(reason: "\(error)")
        }
        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
        #else
        throw IngestError.ocrFailed(reason: "Vision không khả dụng")
        #endif
    }

    /// OCR an image file → ExtractedDocument.
    public func extractImage(at url: URL) throws -> ExtractedDocument {
        #if canImport(Vision)
        guard let cg = Self.loadCGImage(url) else {
            throw IngestError.unreadableFile(reason: "không đọc được ảnh")
        }
        let text = try recognize(cgImage: cg)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw IngestError.emptyExtraction
        }
        return ExtractedDocument(
            fullText: PlainTextExtractor.normalize(text),
            metadata: DocumentMetadata(title: url.deletingPathExtension().lastPathComponent,
                                       sourceURL: url.absoluteString)
        )
        #else
        throw IngestError.ocrFailed(reason: "Vision không khả dụng")
        #endif
    }

    static func loadCGImage(_ url: URL) -> CGImage? {
        #if canImport(AppKit)
        guard let img = NSImage(contentsOf: url) else { return nil }
        var rect = CGRect(origin: .zero, size: img.size)
        return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #elseif canImport(UIKit)
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return nil }
        return img.cgImage
        #else
        return nil
        #endif
    }
}

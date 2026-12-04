import Foundation
import AppKit
import CoreGraphics
import ImageIO
import PDFKit
import AVFoundation
import UniformTypeIdentifiers

public enum MediaProcessorError: LocalizedError {
    case unreadableImage(String)
    case destinationFailed(String)
    case finalizeFailed(String)
    case insufficientPDFs
    case emptyImages
    case unreadablePDF(String)
    case documentConversionFailed(String)
    case emptyArchive
    case archiveFailed(String)
    case videoExportUnavailable
    case videoExportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableImage(let name): return "Image unreadable: \(name)"
        case .destinationFailed(let name): return "Cannot create output: \(name)"
        case .finalizeFailed(let name): return "Failed to save output: \(name)"
        case .insufficientPDFs: return "Select at least 2 PDF files to merge."
        case .emptyImages: return "No images to convert to PDF."
        case .unreadablePDF(let name): return "PDF unreadable or empty: \(name)"
        case .documentConversionFailed(let msg): return "Document conversion failed: \(msg)"
        case .emptyArchive: return "No files to archive."
        case .archiveFailed(let msg): return "ZIP archive failed: \(msg)"
        case .videoExportUnavailable: return "Video export session unavailable."
        case .videoExportFailed(let msg): return "Video compression failed: \(msg)"
        }
    }
}

public enum MediaProcessor {
    public static func ensureOutputDirectory(_ dirPath: String) throws -> URL {
        let url = URL(fileURLWithPath: dirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func uniqueURL(in dir: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent("\(baseName).\(ext)")
        var index = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(baseName)-\(index).\(ext)")
            index += 1
        }
        return candidate
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func utType(for format: ImageOutputFormat) -> CFString {
        switch format {
        case .jpg: return UTType.jpeg.identifier as CFString
        case .png: return UTType.png.identifier as CFString
        case .heic: return UTType.heic.identifier as CFString
        case .tiff: return UTType.tiff.identifier as CFString
        }
    }

    /// Converts and optionally resizes & strips EXIF metadata from an image using Apple ImageIO.
    public static func convertImage(
        inputURL: URL,
        format: ImageOutputFormat,
        quality: Double = 0.82,
        maxDimension: Int = 1920,
        stripEXIF: Bool = true,
        outputDir: URL
    ) throws -> ConversionResult {
        guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil) else {
            throw MediaProcessorError.unreadableImage(inputURL.lastPathComponent)
        }

        let cgImage: CGImage
        if maxDimension > 0 {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension
            ]
            if let resized = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                cgImage = resized
            } else if let full = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                cgImage = full
            } else {
                throw MediaProcessorError.unreadableImage(inputURL.lastPathComponent)
            }
        } else {
            guard let full = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                throw MediaProcessorError.unreadableImage(inputURL.lastPathComponent)
            }
            cgImage = full
        }

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: "\(baseName)_dropkit", ext: format.fileExtension)

        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, utType(for: format), 1, nil) else {
            throw MediaProcessorError.destinationFailed(outURL.lastPathComponent)
        }

        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, quality))
        ]
        if !stripEXIF, let srcProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let exif = srcProps[kCGImagePropertyExifDictionary] {
                props[kCGImagePropertyExifDictionary] = exif
            }
            if let gps = srcProps[kCGImagePropertyGPSDictionary] {
                props[kCGImagePropertyGPSDictionary] = gps
            }
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw MediaProcessorError.finalizeFailed(outURL.lastPathComponent)
        }

        let orig = fileSize(inputURL)
        let out = fileSize(outURL)
        return ConversionResult(
            outputURL: outURL,
            originalBytes: orig,
            outputBytes: out,
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    /// Merges multiple PDF files into a single PDF document using Apple PDFKit.
    public static func mergePDFs(inputURLs: [URL], outputDir: URL) throws -> ConversionResult {
        guard inputURLs.count >= 2 else {
            throw MediaProcessorError.insufficientPDFs
        }

        let merged = PDFDocument()
        var totalOriginal: Int64 = 0
        var pageIndex = 0

        for url in inputURLs {
            totalOriginal += fileSize(url)
            guard let doc = PDFDocument(url: url) else { continue }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i) {
                    merged.insert(page, at: pageIndex)
                    pageIndex += 1
                }
            }
        }

        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let outURL = uniqueURL(in: outputDir, baseName: "Merged-\(df.string(from: Date()))", ext: "pdf")
        guard merged.write(to: outURL) else {
            throw MediaProcessorError.finalizeFailed(outURL.lastPathComponent)
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: totalOriginal,
            outputBytes: fileSize(outURL),
            summary: "\(inputURLs.count) PDF → \(outURL.lastPathComponent) (\(merged.pageCount)p)"
        )
    }

    /// Combines one or more images into a multi-page PDF document.
    public static func imagesToPDF(inputURLs: [URL], outputDir: URL) throws -> ConversionResult {
        guard !inputURLs.isEmpty else {
            throw MediaProcessorError.emptyImages
        }

        let pdfDoc = PDFDocument()
        var totalOriginal: Int64 = 0
        var pageIndex = 0

        for url in inputURLs {
            totalOriginal += fileSize(url)
            guard let nsImage = NSImage(contentsOf: url),
                  let page = PDFPage(image: nsImage) else { continue }
            pdfDoc.insert(page, at: pageIndex)
            pageIndex += 1
        }

        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let outURL = uniqueURL(in: outputDir, baseName: "Images-\(df.string(from: Date()))", ext: "pdf")
        guard pdfDoc.write(to: outURL) else {
            throw MediaProcessorError.finalizeFailed(outURL.lastPathComponent)
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: totalOriginal,
            outputBytes: fileSize(outURL),
            summary: "\(pageIndex) IMG → \(outURL.lastPathComponent)"
        )
    }

    /// Compresses a video file to 720p H.264 MP4 using Apple AVFoundation hardware acceleration.
    public static func compressVideo(inputURL: URL, outputDir: URL) async throws -> ConversionResult {
        let asset = AVURLAsset(url: inputURL)
        let preset = AVAssetExportPreset1280x720
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw MediaProcessorError.videoExportUnavailable
        }

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: "\(baseName)_720p", ext: "mp4")
        session.outputURL = outURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                cont.resume()
            }
        }

        if session.status != .completed {
            throw MediaProcessorError.videoExportFailed(session.error?.localizedDescription ?? "status=\(session.status.rawValue)")
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: fileSize(inputURL),
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    // MARK: - PDF Conversions (PNG / JPG / Word / TXT / Compress / Split)

    /// Renders every page of a PDF to PNG or JPG using Apple PDFKit + CoreGraphics.
    public static func pdfToImages(
        inputURL: URL,
        format: ImageOutputFormat,
        scale: CGFloat = 2.0,
        quality: Double = 0.88,
        outputDir: URL
    ) throws -> [ConversionResult] {
        guard let doc = PDFDocument(url: inputURL), doc.pageCount > 0 else {
            throw MediaProcessorError.unreadablePDF(inputURL.lastPathComponent)
        }

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let targetDir: URL
        if doc.pageCount > 1 {
            let folder = uniqueDirectory(in: outputDir, baseName: "\(baseName)_\(format.fileExtension)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            targetDir = folder
        } else {
            targetDir = outputDir
        }

        let origBytes = fileSize(inputURL)
        var results: [ConversionResult] = []

        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            guard let cgImage = renderPDFPage(page, scale: scale) else {
                throw MediaProcessorError.destinationFailed("\(baseName)_p\(i + 1)")
            }

            let outName = doc.pageCount == 1
                ? "\(baseName)_dropkit"
                : String(format: "%@_p%02d", baseName, i + 1)
            let outURL = uniqueURL(in: targetDir, baseName: outName, ext: format.fileExtension)

            guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, utType(for: format), 1, nil) else {
                throw MediaProcessorError.destinationFailed(outURL.lastPathComponent)
            }
            let props: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, quality))
            ]
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                throw MediaProcessorError.finalizeFailed(outURL.lastPathComponent)
            }

            results.append(ConversionResult(
                outputURL: outURL,
                originalBytes: origBytes / Int64(max(1, doc.pageCount)),
                outputBytes: fileSize(outURL),
                summary: "\(inputURL.lastPathComponent) p\(i + 1) → \(outURL.lastPathComponent)"
            ))
        }

        if results.isEmpty {
            throw MediaProcessorError.unreadablePDF(inputURL.lastPathComponent)
        }
        return results
    }

    /// Extracts plain text from all pages of a PDF into a UTF-8 .txt file.
    public static func pdfToText(inputURL: URL, outputDir: URL) throws -> ConversionResult {
        guard let doc = PDFDocument(url: inputURL), doc.pageCount > 0 else {
            throw MediaProcessorError.unreadablePDF(inputURL.lastPathComponent)
        }

        var chunks: [String] = []
        for i in 0..<doc.pageCount {
            if let text = doc.page(at: i)?.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if doc.pageCount > 1 {
                    chunks.append("--- Page \(i + 1) ---\n\(text)")
                } else {
                    chunks.append(text)
                }
            }
        }
        let combined = chunks.joined(separator: "\n\n")
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: baseName, ext: "txt")
        try combined.write(to: outURL, atomically: true, encoding: .utf8)

        return ConversionResult(
            outputURL: outURL,
            originalBytes: fileSize(inputURL),
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    /// Converts a PDF to Word (.docx).
    /// 1) Uses Python `pdf2docx` if installed (true editable Word tables, paragraphs & styling — avoids LibreOffice's broken text-box export).
    /// 2) Falls back to native macOS PDFKit + textutil (zero external dependencies, clean editable paragraphs).
    public static func pdfToWord(inputURL: URL, outputDir: URL) throws -> ConversionResult {
        guard let doc = PDFDocument(url: inputURL), doc.pageCount > 0 else {
            throw MediaProcessorError.unreadablePDF(inputURL.lastPathComponent)
        }

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: baseName, ext: "docx")

        // 1. High-fidelity pdf2docx path if available
        if let python = findPythonWithPDF2Docx() {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-p2d-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let produced = tmpDir.appendingPathComponent("\(baseName).docx")
            let script = """
import sys
from pdf2docx import Converter
cv = Converter(sys.argv[1])
cv.convert(sys.argv[2])
cv.close()
"""
            let status = runProcess(
                executable: python,
                arguments: ["-c", script, inputURL.path, produced.path]
            )
            if status == 0, FileManager.default.fileExists(atPath: produced.path), fileSize(produced) > 0 {
                try FileManager.default.copyItem(at: produced, to: outURL)
                return ConversionResult(
                    outputURL: outURL,
                    originalBytes: fileSize(inputURL),
                    outputBytes: fileSize(outURL),
                    summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
                )
            }
        }
        // 2. Native macOS zero-dependency fallback (PDFKit attributed text -> RTF -> textutil DOCX)
        let combined = NSMutableAttributedString()
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            if i > 0 {
                combined.append(NSAttributedString(string: "\n\n"))
            }
            if let attr = page.attributedString, attr.length > 0 {
                combined.append(attr)
            } else if let plain = page.string, !plain.isEmpty {
                combined.append(NSAttributedString(string: plain))
            }
        }

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-docx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let rtfURL = tmpDir.appendingPathComponent("\(baseName).rtf")
        let range = NSRange(location: 0, length: combined.length)
        if let rtfData = try? combined.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
            try rtfData.write(to: rtfURL)
        } else {
            try (combined.string).write(to: rtfURL, atomically: true, encoding: .utf8)
        }

        let status = runProcess(
            executable: "/usr/bin/textutil",
            arguments: ["-convert", "docx", "-output", outURL.path, rtfURL.path]
        )
        guard status == 0, FileManager.default.fileExists(atPath: outURL.path) else {
            throw MediaProcessorError.documentConversionFailed("textutil exit=\(status)")
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: fileSize(inputURL),
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    /// Re-encodes PDF pages with JPEG compression to shrink large scanned or image-heavy PDFs.
    /// Never inflates an already-compact vector/text PDF beyond its original size.
    public static func compressPDF(
        inputURL: URL,
        quality: Double = 0.65,
        scale: CGFloat = 1.5,
        outputDir: URL
    ) throws -> ConversionResult {
        guard let doc = PDFDocument(url: inputURL), doc.pageCount > 0 else {
            throw MediaProcessorError.unreadablePDF(inputURL.lastPathComponent)
        }

        let origBytes = fileSize(inputURL)
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: "\(baseName)_compressed", ext: "pdf")

        func buildCompressed(scale s: CGFloat, quality q: Double) -> PDFDocument {
            let result = PDFDocument()
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i),
                      let cgImage = renderPDFPage(page, scale: s) else { continue }
                let jpegData = NSMutableData()
                guard let dest = CGImageDestinationCreateWithData(jpegData, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(dest, cgImage, [kCGImageDestinationLossyCompressionQuality: max(0.25, min(0.9, q))] as CFDictionary)
                guard CGImageDestinationFinalize(dest),
                      let nsImage = NSImage(data: jpegData as Data),
                      let newPage = PDFPage(image: nsImage) else { continue }
                result.insert(newPage, at: result.pageCount)
            }
            return result
        }

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-cmp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let firstURL = tmpDir.appendingPathComponent("pass1.pdf")
        let pass1 = buildCompressed(scale: scale, quality: quality)
        guard pass1.pageCount > 0, pass1.write(to: firstURL) else {
            throw MediaProcessorError.finalizeFailed(outURL.lastPathComponent)
        }

        var chosenURL = firstURL
        if fileSize(firstURL) >= origBytes {
            let secondURL = tmpDir.appendingPathComponent("pass2.pdf")
            let pass2 = buildCompressed(scale: min(scale, 1.15), quality: min(quality, 0.50))
            if pass2.pageCount > 0, pass2.write(to: secondURL), fileSize(secondURL) < fileSize(chosenURL) {
                chosenURL = secondURL
            }
        }

        if fileSize(chosenURL) >= origBytes {
            // Already smaller than any rasterized version — preserve original without inflating.
            try FileManager.default.copyItem(at: inputURL, to: outURL)
        } else {
            try FileManager.default.copyItem(at: chosenURL, to: outURL)
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: origBytes,
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    /// Splits a multi-page PDF into individual single-page PDF files inside a folder.
    public static func splitPDF(inputURL: URL, outputDir: URL) throws -> [ConversionResult] {
        guard let doc = PDFDocument(url: inputURL), doc.pageCount > 0 else {
            throw MediaProcessorError.unreadablePDF(inputURL.lastPathComponent)
        }

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let folder = uniqueDirectory(in: outputDir, baseName: "\(baseName)_pages")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let perPageOrig = fileSize(inputURL) / Int64(max(1, doc.pageCount))
        var results: [ConversionResult] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let single = PDFDocument()
            single.insert(page, at: 0)
            let outURL = folder.appendingPathComponent(String(format: "%@_p%02d.pdf", baseName, i + 1))
            guard single.write(to: outURL) else {
                throw MediaProcessorError.finalizeFailed(outURL.lastPathComponent)
            }
            results.append(ConversionResult(
                outputURL: outURL,
                originalBytes: perPageOrig,
                outputBytes: fileSize(outURL),
                summary: "\(inputURL.lastPathComponent) p\(i + 1) → \(outURL.lastPathComponent)"
            ))
        }
        return results
    }

    // MARK: - Document Conversions (Word/RTF/TXT/HTML -> PDF & format conversion)

    /// Converts Word (DOCX/DOC), RTF, ODT, HTML, TXT, or Markdown files to PDF.
    /// Uses LibreOffice headless if installed for high-fidelity layout, otherwise falls back to native macOS AppKit print-to-PDF.
    public static func documentToPDF(inputURL: URL, outputDir: URL) throws -> ConversionResult {
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: baseName, ext: "pdf")

        // 1. LibreOffice headless path with isolated UserInstallation profile
        if let soffice = findLibreOffice() {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-lo-pdf-\(UUID().uuidString)", isDirectory: true)
            let profileDir = tmpDir.appendingPathComponent("profile", isDirectory: true)
            try? FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let status = runProcess(
                executable: soffice,
                arguments: [
                    "--headless",
                    "--nologo",
                    "--nodefault",
                    "--norestore",
                    "-env:UserInstallation=file://\(profileDir.path)",
                    "--convert-to", "pdf",
                    "--outdir", tmpDir.path,
                    inputURL.path
                ]
            )
            let produced = tmpDir.appendingPathComponent("\(baseName).pdf")
            if status == 0, FileManager.default.fileExists(atPath: produced.path), fileSize(produced) > 0 {
                try FileManager.default.copyItem(at: produced, to: outURL)
                return ConversionResult(
                    outputURL: outURL,
                    originalBytes: fileSize(inputURL),
                    outputBytes: fileSize(outURL),
                    summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
                )
            }
        }

        // 2. Native macOS zero-dependency fallback via NSAttributedString -> NSPrintOperation PDF
        let attributed: NSAttributedString
        if let loaded = try? NSAttributedString(url: inputURL, options: [:], documentAttributes: nil) {
            attributed = loaded
        } else if let plain = try? String(contentsOf: inputURL, encoding: .utf8) {
            attributed = NSAttributedString(
                string: plain,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.black
                ]
            )
        } else {
            throw MediaProcessorError.documentConversionFailed("Cannot read \(inputURL.lastPathComponent)")
        }

        let pdfData = renderAttributedStringToPDF(attributed)
        guard !pdfData.isEmpty else {
            throw MediaProcessorError.documentConversionFailed("Native PDF rendering failed")
        }
        try pdfData.write(to: outURL)

        return ConversionResult(
            outputURL: outURL,
            originalBytes: fileSize(inputURL),
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    /// Converts documents between DOCX, RTF, TXT, and HTML using native macOS textutil (with .md & .odt handling).
    public static func convertDocument(
        inputURL: URL,
        format: DocumentOutputFormat,
        outputDir: URL
    ) throws -> ConversionResult {
        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let ext = inputURL.pathExtension.lowercased()
        let outURL = uniqueURL(in: outputDir, baseName: baseName, ext: format.fileExtension)

        // ODT is not supported by Apple textutil — use LibreOffice with isolated profile if present
        if ext == "odt", let soffice = findLibreOffice() {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-lo-doc-\(UUID().uuidString)", isDirectory: true)
            let profileDir = tmpDir.appendingPathComponent("profile", isDirectory: true)
            try? FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let status = runProcess(
                executable: soffice,
                arguments: [
                    "--headless", "--nologo", "--nodefault", "--norestore",
                    "-env:UserInstallation=file://\(profileDir.path)",
                    "--convert-to", format.fileExtension,
                    "--outdir", tmpDir.path,
                    inputURL.path
                ]
            )
            let produced = tmpDir.appendingPathComponent("\(baseName).\(format.fileExtension)")
            if status == 0, FileManager.default.fileExists(atPath: produced.path), fileSize(produced) > 0 {
                try FileManager.default.copyItem(at: produced, to: outURL)
                return ConversionResult(
                    outputURL: outURL,
                    originalBytes: fileSize(inputURL),
                    outputBytes: fileSize(outURL),
                    summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
                )
            }
        }

        // Apple textutil rejects unknown extensions like .md — stage as .txt first
        var sourceURL = inputURL
        var cleanupDir: URL?
        if ext == "md" || ext == "markdown" {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-md-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let staged = tmpDir.appendingPathComponent("\(baseName).txt")
            try FileManager.default.copyItem(at: inputURL, to: staged)
            sourceURL = staged
            cleanupDir = tmpDir
        }
        defer {
            if let dir = cleanupDir {
                try? FileManager.default.removeItem(at: dir)
            }
        }

        let status = runProcess(
            executable: "/usr/bin/textutil",
            arguments: ["-convert", format.fileExtension, "-output", outURL.path, sourceURL.path]
        )
        guard status == 0, FileManager.default.fileExists(atPath: outURL.path) else {
            throw MediaProcessorError.documentConversionFailed("textutil failed (exit=\(status))")
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: fileSize(inputURL),
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }
    // MARK: - Audio Extraction & ZIP Archiving

    /// Extracts M4A audio track from a video file using Apple AVFoundation.
    public static func extractAudio(inputURL: URL, outputDir: URL) async throws -> ConversionResult {
        let asset = AVURLAsset(url: inputURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw MediaProcessorError.videoExportUnavailable
        }

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        let outURL = uniqueURL(in: outputDir, baseName: "\(baseName)_audio", ext: "m4a")
        session.outputURL = outURL
        session.outputFileType = .m4a

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { cont.resume() }
        }

        if session.status != .completed {
            throw MediaProcessorError.videoExportFailed(session.error?.localizedDescription ?? "status=\(session.status.rawValue)")
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: fileSize(inputURL),
            outputBytes: fileSize(outURL),
            summary: "\(inputURL.lastPathComponent) → \(outURL.lastPathComponent)"
        )
    }

    /// Compresses one or more files into a single ZIP archive using macOS ditto.
    public static func zipFiles(inputURLs: [URL], outputDir: URL) throws -> ConversionResult {
        guard !inputURLs.isEmpty else {
            throw MediaProcessorError.emptyArchive
        }

        let tmpStage = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpStage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpStage) }

        var totalOrig: Int64 = 0
        for url in inputURLs {
            totalOrig += fileSize(url)
            let dest = tmpStage.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: dest)
        }

        let baseName: String
        if inputURLs.count == 1 {
            baseName = inputURLs[0].deletingPathExtension().lastPathComponent
        } else {
            let df = DateFormatter()
            df.dateFormat = "yyyyMMdd-HHmmss"
            baseName = "DropKit-\(df.string(from: Date()))"
        }
        let outURL = uniqueURL(in: outputDir, baseName: baseName, ext: "zip")

        let status = runProcess(
            executable: "/usr/bin/ditto",
            arguments: ["-c", "-k", "--sequesterRsrc", tmpStage.path, outURL.path]
        )
        guard status == 0, FileManager.default.fileExists(atPath: outURL.path) else {
            throw MediaProcessorError.archiveFailed("ditto exit=\(status)")
        }

        return ConversionResult(
            outputURL: outURL,
            originalBytes: totalOrig,
            outputBytes: fileSize(outURL),
            summary: "\(inputURLs.count) → \(outURL.lastPathComponent)"
        )
    }

    // MARK: - Private Helpers

    private static func uniqueDirectory(in dir: URL, baseName: String) -> URL {
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent(baseName, isDirectory: true)
        var index = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(baseName)-\(index)", isDirectory: true)
            index += 1
        }
        return candidate
    }

    /// Renders a PDFPage respecting its cropBox and page rotation (0/90/180/270) onto a crisp white RGB canvas.
    private static func renderPDFPage(_ page: PDFPage, scale: CGFloat) -> CGImage? {
        let cropBox = page.bounds(for: .cropBox)
        let rotation = ((page.rotation % 360) + 360) % 360
        let rotatedSize: CGSize = (rotation == 90 || rotation == 270)
            ? CGSize(width: cropBox.height, height: cropBox.width)
            : cropBox.size

        let width = max(1, Int((rotatedSize.width * scale).rounded()))
        let height = max(1, Int((rotatedSize.height * scale).rounded()))

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        ctx.concatenate(page.transform(for: .cropBox))
        page.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()

        return ctx.makeImage()
    }

    private static func findPythonWithPDF2Docx() -> String? {
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            if runProcess(executable: path, arguments: ["-c", "import pdf2docx"]) == 0 {
                return path
            }
        }
        return nil
    }

    private static func findLibreOffice() -> String? {
        let candidates = [
            "/opt/homebrew/bin/soffice",
            "/usr/local/bin/soffice",
            "/Applications/LibreOffice.app/Contents/MacOS/soffice"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    private static func runProcess(executable: String, arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        // Use nullDevice instead of unread Pipe() to prevent 64KB buffer deadlocks on verbose output.
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }
    private static func renderAttributedStringToPDF(_ attributed: NSAttributedString) -> Data {
        let block = { () -> Data in
            let pageWidth: CGFloat = 595.2 // A4 points
            let pageHeight: CGFloat = 841.8
            let margin: CGFloat = 48.0
            let contentWidth = pageWidth - margin * 2

            let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: pageHeight - margin * 2))
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.textContainer?.widthTracksTextView = true
            textView.textStorage?.setAttributedString(attributed)
            textView.layoutManager?.ensureLayout(for: textView.textContainer!)
            textView.sizeToFit()

            let printInfo = NSPrintInfo()
            printInfo.paperSize = NSSize(width: pageWidth, height: pageHeight)
            printInfo.topMargin = margin
            printInfo.bottomMargin = margin
            printInfo.leftMargin = margin
            printInfo.rightMargin = margin
            printInfo.horizontalPagination = .fit
            printInfo.verticalPagination = .automatic

            let data = NSMutableData()
            let op = NSPrintOperation.pdfOperation(with: textView, inside: textView.bounds, to: data, printInfo: printInfo)
            op.showsPrintPanel = false
            op.showsProgressPanel = false
            op.run()
            return data as Data
        }
        if Thread.isMainThread {
            return block()
        } else {
            return DispatchQueue.main.sync(execute: block)
        }
    }
}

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
    case videoExportUnavailable
    case videoExportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableImage(let name): return "Image unreadable: \(name)"
        case .destinationFailed(let name): return "Cannot create output: \(name)"
        case .finalizeFailed(let name): return "Failed to save output: \(name)"
        case .insufficientPDFs: return "Select at least 2 PDF files to merge."
        case .emptyImages: return "No images to convert to PDF."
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
}

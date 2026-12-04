import XCTest
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import DropKitCore

final class DropKitCoreTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dropkit-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createSamplePNG(at url: URL, width: Int = 800, height: Int = 600) throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("CGContext failed")
            return
        }
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.85, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(red: 0.95, green: 0.3, blue: 0.2, alpha: 1.0)
        ctx.fill(CGRect(x: 100, y: 100, width: 300, height: 200))
        guard let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            XCTFail("PNG destination failed")
            return
        }
        CGImageDestinationAddImage(dest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    func testSettingsStoreRoundTrip() {
        let suiteName = "dropkit.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(defaults: defaults)
        var s = DropKitSettings()
        s.language = .turkish
        s.jpegQuality = 0.75
        s.maxImageDimension = 1280
        s.stripEXIF = false
        store.save(s)

        XCTAssertEqual(store.load(), s)
    }

    func testConvertImagePNGToJPGAndResize() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let input = dir.appendingPathComponent("sample.png")
        try createSamplePNG(at: input, width: 1600, height: 1200)

        let res = try MediaProcessor.convertImage(
            inputURL: input,
            format: .jpg,
            quality: 0.8,
            maxDimension: 800,
            stripEXIF: true,
            outputDir: dir
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: res.outputURL.path))
        XCTAssertEqual(res.outputURL.pathExtension.lowercased(), "jpg")
        XCTAssertGreaterThan(res.outputBytes, 0)

        // Verify resized dimension <= 800
        let src = CGImageSourceCreateWithURL(res.outputURL as CFURL, nil)!
        let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        XCTAssertLessThanOrEqual(max(img.width, img.height), 800)
    }

    func testImagesToPDFAndMergePDFs() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let img1 = dir.appendingPathComponent("a.png")
        let img2 = dir.appendingPathComponent("b.png")
        try createSamplePNG(at: img1, width: 400, height: 300)
        try createSamplePNG(at: img2, width: 400, height: 300)

        let pdf1 = try MediaProcessor.imagesToPDF(inputURLs: [img1], outputDir: dir)
        let pdf2 = try MediaProcessor.imagesToPDF(inputURLs: [img2], outputDir: dir)
        XCTAssertEqual(PDFDocument(url: pdf1.outputURL)?.pageCount, 1)
        XCTAssertEqual(PDFDocument(url: pdf2.outputURL)?.pageCount, 1)

        let merged = try MediaProcessor.mergePDFs(inputURLs: [pdf1.outputURL, pdf2.outputURL], outputDir: dir)
        XCTAssertEqual(PDFDocument(url: merged.outputURL)?.pageCount, 2)
    }

    func testPDFToImagesPNGAndJPG() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let img1 = dir.appendingPathComponent("p1.png")
        let img2 = dir.appendingPathComponent("p2.png")
        try createSamplePNG(at: img1, width: 400, height: 300)
        try createSamplePNG(at: img2, width: 400, height: 300)
        let pdf = try MediaProcessor.imagesToPDF(inputURLs: [img1, img2], outputDir: dir)

        let pngResults = try MediaProcessor.pdfToImages(inputURL: pdf.outputURL, format: .png, scale: 1.5, outputDir: dir)
        XCTAssertEqual(pngResults.count, 2)
        for res in pngResults {
            XCTAssertTrue(FileManager.default.fileExists(atPath: res.outputURL.path))
            XCTAssertEqual(res.outputURL.pathExtension.lowercased(), "png")
            XCTAssertGreaterThan(res.outputBytes, 0)
        }

        let jpgResults = try MediaProcessor.pdfToImages(inputURL: pdf.outputURL, format: .jpg, scale: 1.5, quality: 0.8, outputDir: dir)
        XCTAssertEqual(jpgResults.count, 2)
        XCTAssertEqual(jpgResults[0].outputURL.pathExtension.lowercased(), "jpg")
    }

    func testDocumentToPDFAndPDFToWordAndText() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Create a real DOCX via textutil from TXT
        let txtURL = dir.appendingPathComponent("hello.txt")
        try "DropKit Document Conversion Test\nMerhaba Dünya".write(to: txtURL, atomically: true, encoding: .utf8)

        let docxRes = try MediaProcessor.convertDocument(inputURL: txtURL, format: .docx, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: docxRes.outputURL.path))
        XCTAssertEqual(docxRes.outputURL.pathExtension.lowercased(), "docx")
        XCTAssertGreaterThan(docxRes.outputBytes, 0)

        // Word (DOCX) -> PDF
        let pdfRes = try MediaProcessor.documentToPDF(inputURL: docxRes.outputURL, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdfRes.outputURL.path))
        XCTAssertEqual(pdfRes.outputURL.pathExtension.lowercased(), "pdf")
        XCTAssertGreaterThanOrEqual(PDFDocument(url: pdfRes.outputURL)?.pageCount ?? 0, 1)

        // PDF -> TXT
        let extractedTxt = try MediaProcessor.pdfToText(inputURL: pdfRes.outputURL, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedTxt.outputURL.path))
        let content = try String(contentsOf: extractedTxt.outputURL, encoding: .utf8)
        XCTAssertTrue(content.contains("DropKit"))

        // PDF -> Word (DOCX)
        let roundTripDocx = try MediaProcessor.pdfToWord(inputURL: pdfRes.outputURL, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: roundTripDocx.outputURL.path))
        XCTAssertEqual(roundTripDocx.outputURL.pathExtension.lowercased(), "docx")
        XCTAssertGreaterThan(roundTripDocx.outputBytes, 0)
    }

    func testCompressSplitPDFAndZip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let img1 = dir.appendingPathComponent("s1.png")
        let img2 = dir.appendingPathComponent("s2.png")
        try createSamplePNG(at: img1, width: 600, height: 400)
        try createSamplePNG(at: img2, width: 600, height: 400)
        let pdf = try MediaProcessor.imagesToPDF(inputURLs: [img1, img2], outputDir: dir)

        let compressed = try MediaProcessor.compressPDF(inputURL: pdf.outputURL, quality: 0.6, scale: 1.0, outputDir: dir)
        XCTAssertEqual(PDFDocument(url: compressed.outputURL)?.pageCount, 2)

        let split = try MediaProcessor.splitPDF(inputURL: pdf.outputURL, outputDir: dir)
        XCTAssertEqual(split.count, 2)
        for item in split {
            XCTAssertEqual(PDFDocument(url: item.outputURL)?.pageCount, 1)
        }

        let zipped = try MediaProcessor.zipFiles(inputURLs: [img1, img2], outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipped.outputURL.path))
        XCTAssertEqual(zipped.outputURL.pathExtension.lowercased(), "zip")
        XCTAssertGreaterThan(zipped.outputBytes, 0)
    }

    func testMarkdownDocumentConversionAndRealPDFToWord() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let md = dir.appendingPathComponent("notes.md")
        try "# DropKit Test\n\nMarkdown conversion check.".write(to: md, atomically: true, encoding: .utf8)

        let docxRes = try MediaProcessor.convertDocument(inputURL: md, format: .docx, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: docxRes.outputURL.path))
        XCTAssertGreaterThan(docxRes.outputBytes, 0)

        let pdfRes = try MediaProcessor.documentToPDF(inputURL: docxRes.outputURL, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdfRes.outputURL.path))
        XCTAssertGreaterThan(pdfRes.outputBytes, 0)

        let compRes = try MediaProcessor.compressPDF(inputURL: pdfRes.outputURL, outputDir: dir)
        XCTAssertLessThanOrEqual(compRes.outputBytes, compRes.originalBytes)

        let backToWord = try MediaProcessor.pdfToWord(inputURL: pdfRes.outputURL, outputDir: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backToWord.outputURL.path))
        XCTAssertGreaterThan(backToWord.outputBytes, 0)
    }
}

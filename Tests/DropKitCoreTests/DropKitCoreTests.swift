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
}

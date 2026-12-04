import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import DropKitCore

@MainActor
final class AppState: ObservableObject {
    @Published var settings: DropKitSettings {
        didSet { settingsStore.save(settings) }
    }
    @Published var items: [ShelfItem] = []
    @Published var recentResults: [ConversionResult] = []
    @Published var isProcessing: Bool = false
    @Published var statusMessage: String?
    @Published var errorMessage: String?
    @Published var launchAtLogin: Bool = false

    private let settingsStore = SettingsStore()

    init() {
        self.settings = settingsStore.load()
        self.launchAtLogin = Self.currentLaunchAtLogin()
    }

    var imageItems: [ShelfItem] { items.filter { $0.kind == .image } }
    var pdfItems: [ShelfItem] { items.filter { $0.kind == .pdf } }
    var videoItems: [ShelfItem] { items.filter { $0.kind == .video } }

    func addURLs(_ urls: [URL]) {
        errorMessage = nil
        for url in urls {
            guard url.isFileURL else { continue }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                if !items.contains(where: { $0.url == url }) {
                    items.append(ShelfItem(url: url))
                }
            }
        }
    }

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func removeItem(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
    }

    func clearShelf() {
        items.removeAll()
        statusMessage = nil
        errorMessage = nil
    }

    func convertImages(to format: ImageOutputFormat) {
        let targets = imageItems
        guard !targets.isEmpty else { return }
        let lang = settings.language
        let quality = settings.jpegQuality
        let maxDim = settings.maxImageDimension
        let strip = settings.stripEXIF
        let outPath = settings.outputDirectory

        isProcessing = true
        errorMessage = nil
        statusMessage = L10n.t("Görseller dönüştürülüyor...", "Converting images...", lang: lang)

        Task.detached(priority: .userInitiated) {
            do {
                let outDir = try MediaProcessor.ensureOutputDirectory(outPath)
                var produced: [ConversionResult] = []
                for item in targets {
                    let res = try MediaProcessor.convertImage(
                        inputURL: item.url,
                        format: format,
                        quality: quality,
                        maxDimension: maxDim,
                        stripEXIF: strip,
                        outputDir: outDir
                    )
                    produced.append(res)
                }
                let finalProduced = produced
                await MainActor.run {
                    self.isProcessing = false
                    self.recentResults.insert(contentsOf: finalProduced.reversed(), at: 0)
                    if self.recentResults.count > 20 { self.recentResults = Array(self.recentResults.prefix(20)) }
                    let totalOrig = finalProduced.reduce(Int64(0)) { $0 + $1.originalBytes }
                    let totalOut = finalProduced.reduce(Int64(0)) { $0 + $1.outputBytes }
                    let saved = totalOrig > 0 ? Int((Double(totalOrig - totalOut) / Double(totalOrig) * 100.0).rounded()) : 0
                    self.statusMessage = L10n.t(
                        "\(finalProduced.count) görsel \(format.label) yapıldı (\(saved >= 0 ? "-\(saved)%" : "+\(-saved)%"))",
                        "\(finalProduced.count) image(s) → \(format.label) (\(saved >= 0 ? "-\(saved)%" : "+\(-saved)%"))",
                        lang: lang
                    )
                    NSSound(named: "Glass")?.play()
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func mergePDFs() {
        let targets = pdfItems.map(\.url)
        guard targets.count >= 2 else { return }
        let lang = settings.language
        let outPath = settings.outputDirectory

        isProcessing = true
        errorMessage = nil
        statusMessage = L10n.t("PDF'ler birleştiriliyor...", "Merging PDFs...", lang: lang)

        Task.detached(priority: .userInitiated) {
            do {
                let outDir = try MediaProcessor.ensureOutputDirectory(outPath)
                let res = try MediaProcessor.mergePDFs(inputURLs: targets, outputDir: outDir)
                await MainActor.run {
                    self.isProcessing = false
                    self.recentResults.insert(res, at: 0)
                    self.statusMessage = res.summary
                    NSSound(named: "Glass")?.play()
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func imagesToPDF() {
        let targets = imageItems.map(\.url)
        guard !targets.isEmpty else { return }
        let lang = settings.language
        let outPath = settings.outputDirectory

        isProcessing = true
        errorMessage = nil
        statusMessage = L10n.t("PDF oluşturuluyor...", "Building PDF...", lang: lang)

        Task.detached(priority: .userInitiated) {
            do {
                let outDir = try MediaProcessor.ensureOutputDirectory(outPath)
                let res = try MediaProcessor.imagesToPDF(inputURLs: targets, outputDir: outDir)
                await MainActor.run {
                    self.isProcessing = false
                    self.recentResults.insert(res, at: 0)
                    self.statusMessage = res.summary
                    NSSound(named: "Glass")?.play()
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func compressVideos() {
        let targets = videoItems
        guard !targets.isEmpty else { return }
        let lang = settings.language
        let outPath = settings.outputDirectory

        isProcessing = true
        errorMessage = nil
        statusMessage = L10n.t("Video sıkıştırılıyor (720p MP4)...", "Compressing video (720p MP4)...", lang: lang)

        Task {
            do {
                let outDir = try MediaProcessor.ensureOutputDirectory(outPath)
                var produced: [ConversionResult] = []
                for item in targets {
                    let res = try await MediaProcessor.compressVideo(inputURL: item.url, outputDir: outDir)
                    produced.append(res)
                }
                self.isProcessing = false
                self.recentResults.insert(contentsOf: produced.reversed(), at: 0)
                self.statusMessage = produced.last?.summary
                NSSound(named: "Glass")?.play()
            } catch {
                self.isProcessing = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openOutputFolder() {
        if let dir = try? MediaProcessor.ensureOutputDirectory(settings.outputDirectory) {
            NSWorkspace.shared.open(dir)
        }
    }

    func copyFileToPasteboard(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])
        NSSound(named: "Pop")?.play()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLogin = Self.currentLaunchAtLogin()
            } catch {
                launchAtLogin = Self.currentLaunchAtLogin()
            }
        }
    }

    private static func currentLaunchAtLogin() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }
}

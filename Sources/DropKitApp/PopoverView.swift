import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DropKitCore

struct PopoverView: View {
    @ObservedObject var state: AppState
    @State private var selectedTab: Tab = .shelf
    @State private var isDropTargeted = false

    enum Tab: Hashable {
        case shelf, settings, about
    }

    private var lang: AppLanguage { state.settings.language }

    var body: some View {
        VStack(spacing: 0) {
            header
            UpdateBannerView(isTurkish: L10n.isTurkish(lang))
            Divider()

            Group {
                switch selectedTab {
                case .shelf: shelfTab
                case .settings: settingsTab
                case .about: aboutTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footer
        }
        .frame(width: 400, height: 500)
        .background(.thickMaterial)
        .scrollIndicators(.hidden)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text("DropKit")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                if !state.items.isEmpty {
                    Text("\(state.items.count)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.gradient, in: Capsule())
                }
            }

            HStack(spacing: 6) {
                tabPill(.shelf, icon: "tray.full", title: L10n.t("Raf", "Shelf", lang: lang))
                tabPill(.settings, icon: "slider.horizontal.3", title: L10n.t("Ayarlar", "Settings", lang: lang))
                tabPill(.about, icon: "info.circle", title: L10n.t("Hakkında", "About", lang: lang))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func tabPill(_ target: Tab, icon: String, title: String) -> some View {
        let active = selectedTab == target
        return Button {
            selectedTab = target
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(active ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.06)))
            .foregroundStyle(active ? Color.white : Color.primary.opacity(0.82))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var shelfTab: some View {
        VStack(spacing: 10) {
            // Drop Zone (expands smoothly when dragging files over DropKit)
            ZStack {
                RoundedRectangle(cornerRadius: isDropTargeted ? 14 : 10, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1.2, dash: [6, 4])
                    )
                    .background(
                        RoundedRectangle(cornerRadius: isDropTargeted ? 14 : 10, style: .continuous)
                            .fill(isDropTargeted ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.05))
                    )

                if isDropTargeted {
                    VStack(spacing: 8) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .scaleEffect(1.08)
                        Text(L10n.t("Bırak — Rafa Ekle", "Release to Drop on Shelf", lang: lang))
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(.primary)
                        Text(L10n.t("Görsel • PDF • Word • Video • ZIP", "Image • PDF • Word • Video • ZIP", lang: lang))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                    .padding(12)
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.doc.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("Dosyaları buraya sürükle", "Drop files here", lang: lang))
                                .font(.system(size: 12, weight: .semibold))
                            Text(L10n.t("Görsel • PDF • Word • Video • ZIP", "Image • PDF • Word • Video • ZIP", lang: lang))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            state.pickFiles()
                        } label: {
                            Text(L10n.t("Seç", "Browse", lang: lang))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                }
            }
            .frame(height: isDropTargeted ? 128 : 54)
            .padding(.horizontal, isDropTargeted ? 8 : 12)
            .padding(.top, 10)
            .animation(.spring(response: 0.25, dampingFraction: 0.76), value: isDropTargeted)

            // Action Bar (responsive grid, never clips)
            if !state.items.isEmpty {
                VStack(spacing: 6) {
                    if !state.imageItems.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                            actionBtn("→ JPG", icon: "photo", color: .blue) { state.convertImages(to: .jpg) }
                            actionBtn("→ PNG", icon: "photo.fill", color: .teal) { state.convertImages(to: .png) }
                            actionBtn("→ HEIC", icon: "sparkles", color: .purple) { state.convertImages(to: .heic) }
                            actionBtn("→ PDF", icon: "doc.richtext", color: .orange) { state.imagesToPDF() }
                        }
                    }

                    if !state.pdfItems.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                            actionBtn("→ PNG", icon: "photo.fill", color: .teal) { state.pdfToImages(format: .png) }
                            actionBtn("→ JPG", icon: "photo", color: .blue) { state.pdfToImages(format: .jpg) }
                            actionBtn("→ Word", icon: "doc.text.fill", color: .indigo) { state.pdfToWord() }
                            actionBtn("→ TXT", icon: "text.alignleft", color: .gray) { state.pdfToText() }
                        }

                        HStack(spacing: 6) {
                            actionBtn(L10n.t("Sıkıştır", "Compress", lang: lang), icon: "arrow.down.right.and.arrow.up.left", color: .orange) {
                                state.compressPDFs()
                            }
                            actionBtn(L10n.t("Sayfaları Ayır", "Split Pages", lang: lang), icon: "scissors", color: .pink) {
                                state.splitPDFs()
                            }
                            if state.pdfItems.count >= 2 {
                                actionBtn(L10n.t("Birleştir (\(state.pdfItems.count))", "Merge (\(state.pdfItems.count))", lang: lang), icon: "doc.on.doc.fill", color: .red) {
                                    state.mergePDFs()
                                }
                            }
                        }
                    }

                    if !state.documentItems.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                            actionBtn("→ PDF", icon: "doc.richtext.fill", color: .red) { state.documentsToPDF() }
                            actionBtn("→ DOCX", icon: "doc.text.fill", color: .blue) { state.convertDocuments(to: .docx) }
                            actionBtn("→ TXT", icon: "text.alignleft", color: .gray) { state.convertDocuments(to: .txt) }
                            actionBtn("→ HTML", icon: "chevron.left.forwardslash.chevron.right", color: .orange) { state.convertDocuments(to: .html) }
                        }
                    }

                    if !state.videoItems.isEmpty {
                        HStack(spacing: 6) {
                            actionBtn(L10n.t("720p MP4 Sıkıştır", "Compress 720p MP4", lang: lang), icon: "film", color: .indigo) {
                                state.compressVideos()
                            }
                            actionBtn(L10n.t("→ M4A Ses", "→ M4A Audio", lang: lang), icon: "waveform", color: .purple) {
                                state.extractAudioFromVideos()
                            }
                        }
                    }

                    actionBtn(
                        L10n.t("→ ZIP Arşivle (\(state.items.count) dosya)", "→ Archive as ZIP (\(state.items.count))", lang: lang),
                        icon: "archivebox.fill",
                        color: .mint
                    ) {
                        state.zipShelfFiles()
                    }
                }
                .padding(.horizontal, 12)
                .disabled(state.isProcessing)
            }

            // Status / Error Banner
            if state.isProcessing {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(state.statusMessage ?? L10n.t("İşleniyor...", "Processing...", lang: lang))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
            } else if let err = state.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                    Text(err).font(.system(size: 11)).foregroundColor(.red).lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 14)
            } else if let msg = state.statusMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    Text(msg).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Spacer()
                    if let last = state.recentResults.first {
                        Button(L10n.t("Göster", "Reveal", lang: lang)) {
                            state.revealInFinder(last.outputURL)
                        }
                        .controlSize(.mini)
                    }
                }
                .padding(.horizontal, 14)
            }

            // Shelf Items List
            ScrollView {
                VStack(spacing: 6) {
                    if !state.items.isEmpty {
                        HStack {
                            Text(L10n.t("Raftaki Dosyalar (\(state.items.count))", "Shelf Files (\(state.items.count))", lang: lang))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button(L10n.t("Temizle", "Clear", lang: lang)) {
                                state.clearShelf()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundColor(.red.opacity(0.85))
                        }
                        .padding(.horizontal, 14)

                        ForEach(state.items) { item in
                            shelfRow(item)
                        }
                    }

                    if !state.recentResults.isEmpty {
                        HStack {
                            Text(L10n.t("Son Çıktılar", "Recent Outputs", lang: lang))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.primary.opacity(0.7))
                            Spacer()
                            Button {
                                state.openOutputFolder()
                            } label: {
                                Text(L10n.t("Klasörü Aç", "Open Folder", lang: lang))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.primary.opacity(0.88))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(Color.primary.opacity(0.09), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 6)

                        ForEach(state.recentResults.prefix(6)) { res in
                            resultRow(res)
                        }
                    }
                }
                .padding(.bottom, 10)
            }
        }
    }

    private func actionBtn(_ title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func shelfRow(_ item: ShelfItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: iconForKind(item.kind))
                .font(.system(size: 13))
                .foregroundColor(.accentColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(item.formattedSize)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button {
                state.copyFileToPasteboard(item.url)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help(L10n.t("Dosyayı Kopyala", "Copy File", lang: lang))

            Button {
                state.removeItem(item)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 12)
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
    }

    private func resultRow(_ res: ConversionResult) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundColor(.green)
                .font(.system(size: 12))

            VStack(alignment: .leading, spacing: 1) {
                Text(res.outputURL.lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text("\(ByteCountFormatter.string(fromByteCount: res.originalBytes, countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: res.outputBytes, countStyle: .file)) (\(res.savedPercent >= 0 ? "-\(res.savedPercent)%" : "+\(-res.savedPercent)%"))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button {
                state.copyFileToPasteboard(res.outputURL)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)

            Button {
                state.revealInFinder(res.outputURL)
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 12)
        .onDrag {
            NSItemProvider(object: res.outputURL as NSURL)
        }
    }

    private func iconForKind(_ kind: ShelfItemKind) -> String {
        switch kind {
        case .image: return "photo.fill"
        case .pdf: return "doc.richtext.fill"
        case .document: return "doc.text.fill"
        case .video: return "film.fill"
        case .audio: return "waveform"
        case .other: return "doc.fill"
        }
    }

    private var settingsTab: some View {
        Form {
            Section(L10n.t("Görsel Dönüştürme", "Image Conversion", lang: lang)) {
                HStack {
                    Text(L10n.t("JPG/HEIC Kalitesi", "JPG/HEIC Quality", lang: lang))
                    Spacer()
                    Text("\(Int(state.settings.jpegQuality * 100))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $state.settings.jpegQuality, in: 0.4...1.0, step: 0.05)

                Picker(L10n.t("Maks. Boyut", "Max Dimension", lang: lang), selection: $state.settings.maxImageDimension) {
                    Text(L10n.t("Orijinal", "Original", lang: lang)).tag(0)
                    Text("1280 px").tag(1280)
                    Text("1920 px (Full HD)").tag(1920)
                    Text("2560 px (2K)").tag(2560)
                    Text("3840 px (4K)").tag(3840)
                }

                Toggle(L10n.t("EXIF / GPS verisini temizle", "Strip EXIF / GPS metadata", lang: lang), isOn: $state.settings.stripEXIF)
            }

            Section(L10n.t("Genel", "General", lang: lang)) {
                Picker(L10n.t("Dil", "Language", lang: lang), selection: $state.settings.language) {
                    ForEach(AppLanguage.allCases) { l in
                        Text(l.displayName).tag(l)
                    }
                }

                Toggle(L10n.t("Oturum açılışında başlat", "Launch at login", lang: lang), isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))

                HStack {
                    Text(L10n.t("Çıktı Klasörü", "Output Folder", lang: lang))
                    Spacer()
                    Button(L10n.t("Finder'da Aç", "Open in Finder", lang: lang)) {
                        state.openOutputFolder()
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 40))
                .foregroundColor(.accentColor)
            Text("DropKit v\(UpdateManager.shared.currentVersion)")
                .font(.system(size: 16, weight: .bold))
            Text(L10n.t(
                "Hafif, %100 yerel dosya rafı ve görsel/PDF/video dönüştürücü.\nApple ImageIO, PDFKit ve AVFoundation ile sıfır dış bağımlılık.",
                "Lightweight, 100% local file shelf & image/PDF/video converter.\nZero external dependencies using Apple ImageIO, PDFKit & AVFoundation.",
                lang: lang
            ))
            .font(.system(size: 12))
            .multilineTextAlignment(.center)
            .foregroundColor(.secondary)
            .padding(.horizontal, 24)

            Text("⌥⇧D — \(L10n.t("Rafı Aç / Kapat", "Toggle Shelf", lang: lang))")
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.12), in: Capsule())

            UpdateCheckButton(isTurkish: L10n.isTurkish(lang))

            Text("MIT License • Tugay Oktay Okay")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
        }
    }

    private var footer: some View {
        HStack {
            Text("⌥⇧D")
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
            Spacer()
            Button(L10n.t("Çıkış", "Quit", lang: lang)) {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var resolved: URL?
                    if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                        resolved = URL(string: str)
                    } else if let url = item as? URL {
                        resolved = url
                    }
                    if let url = resolved {
                        DispatchQueue.main.async {
                            state.addURLs([url])
                        }
                    }
                }
            }
        }
        return accepted
    }
}

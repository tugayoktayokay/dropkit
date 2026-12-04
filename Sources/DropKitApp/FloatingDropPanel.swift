import AppKit
import SwiftUI
import DropKitCore

@MainActor
final class FloatingDropPanelModel: ObservableObject {
    @Published var isHoveringDrop: Bool = false
    @Published var fileCountHint: Int = 0
}

private struct FloatingDropShelfView: View {
    @ObservedObject var model: FloatingDropPanelModel
    let lang: AppLanguage

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: model.isHoveringDrop ? 20 : 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: model.isHoveringDrop ? 20 : 16, style: .continuous)
                        .strokeBorder(
                            model.isHoveringDrop ? Color.accentColor : Color.white.opacity(0.28),
                            style: StrokeStyle(
                                lineWidth: model.isHoveringDrop ? 2.5 : 1.5,
                                dash: [7, 5]
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: model.isHoveringDrop ? 20 : 16, style: .continuous)
                        .fill(model.isHoveringDrop ? Color.accentColor.opacity(0.14) : Color.clear)
                )
                .shadow(color: Color.black.opacity(model.isHoveringDrop ? 0.35 : 0.22), radius: model.isHoveringDrop ? 18 : 10, y: 6)

            VStack(spacing: model.isHoveringDrop ? 10 : 6) {
                Image(systemName: model.isHoveringDrop ? "tray.and.arrow.down.fill" : "arrow.down.doc.fill")
                    .font(.system(size: model.isHoveringDrop ? 34 : 24, weight: .semibold))
                    .foregroundColor(model.isHoveringDrop ? .accentColor : .primary)
                    .scaleEffect(model.isHoveringDrop ? 1.1 : 1.0)

                Text(model.isHoveringDrop
                     ? L10n.t("Bırak — Rafa Ekle", "Release to Drop on Shelf", lang: lang)
                     : L10n.t("DropKit Rafı", "DropKit Shelf", lang: lang))
                    .font(.system(size: model.isHoveringDrop ? 14 : 12, weight: .bold))
                    .foregroundColor(.primary)

                Text(model.fileCountHint > 1
                     ? L10n.t("\(model.fileCountHint) dosya hazır", "\(model.fileCountHint) files ready", lang: lang)
                     : L10n.t("Görsel • PDF • Video dönüştür / birleştir", "Convert • Merge PDF • Compress Video", lang: lang))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(16)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.26, dampingFraction: 0.74), value: model.isHoveringDrop)
    }
}

private final class DropTargetHostingView<Content: View>: NSHostingView<Content> {
    var onDragEntered: ((Int) -> Void)?
    var onDragExited: (() -> Void)?
    var onDropURLs: (([URL]) -> Void)?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes([.fileURL])
    }

    @MainActor @preconcurrency required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let count = sender.draggingPasteboard.pasteboardItems?.count ?? 1
        onDragEntered?(count)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragExited?()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else {
            onDragExited?()
            return false
        }
        onDropURLs?(urls)
        return true
    }
}

@MainActor
final class FloatingDropPanelController {
    private var panel: NSPanel?
    private let model = FloatingDropPanelModel()
    private var hideWorkItem: DispatchWorkItem?
    private var anchorCenterX: CGFloat = 0
    private var anchorTopY: CGFloat = 0

    var onDropURLs: (([URL]) -> Void)?

    private let compactSize = NSSize(width: 260, height: 120)
    private let expandedSize = NSSize(width: 350, height: 174)

    func showNear(statusButton: NSStatusBarButton, lang: AppLanguage, fileCount: Int = 1) {
        cancelScheduledHide()
        model.fileCountHint = fileCount

        guard let buttonWindow = statusButton.window else { return }
        let buttonFrame = buttonWindow.convertToScreen(statusButton.convert(statusButton.bounds, to: nil))
        anchorCenterX = buttonFrame.midX
        anchorTopY = buttonFrame.minY - 6

        if panel == nil {
            let p = NSPanel(
                contentRect: frameFor(size: compactSize),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .statusBar
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

            let host = DropTargetHostingView(rootView: FloatingDropShelfView(model: model, lang: lang))
            host.onDragEntered = { [weak self] count in
                Task { @MainActor in
                    self?.expand(fileCount: count)
                }
            }
            host.onDragExited = { [weak self] in
                Task { @MainActor in
                    self?.shrinkAndScheduleHide(delay: 0.45)
                }
            }
            host.onDropURLs = { [weak self] urls in
                Task { @MainActor in
                    self?.hideImmediately()
                    self?.onDropURLs?(urls)
                }
            }
            p.contentView = host
            panel = p
        } else if let host = panel?.contentView as? DropTargetHostingView<FloatingDropShelfView> {
            host.rootView = FloatingDropShelfView(model: model, lang: lang)
        }

        if let p = panel, !p.isVisible {
            p.setFrame(frameFor(size: compactSize), display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().alphaValue = 1
            }
        }
    }

    func expand(fileCount: Int) {
        cancelScheduledHide()
        model.fileCountHint = fileCount
        model.isHoveringDrop = true
        animateFrame(to: expandedSize)
    }

    func shrinkAndScheduleHide(delay: TimeInterval = 0.55) {
        model.isHoveringDrop = false
        animateFrame(to: compactSize)
        cancelScheduledHide()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.hideImmediately()
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func hideImmediately() {
        cancelScheduledHide()
        model.isHoveringDrop = false
        guard let p = panel, p.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            p.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                p.orderOut(nil)
            }
        })
    }

    private func cancelScheduledHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private func frameFor(size: NSSize) -> NSRect {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchorCenterX, y: anchorTopY)) }) ?? NSScreen.main
        var x = anchorCenterX - size.width / 2
        if let vf = screen?.visibleFrame {
            x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        }
        let y = anchorTopY - size.height
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func animateFrame(to size: NSSize) {
        guard let p = panel else { return }
        let target = frameFor(size: size)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().setFrame(target, display: true)
        }
    }
}

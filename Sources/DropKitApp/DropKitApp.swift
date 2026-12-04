import AppKit
import SwiftUI
import Carbon
import DropKitCore

@main
struct DropKitMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// Overlay view on the status bar button so dragging files directly onto the menu bar icon expands the floating drop shelf.
final class StatusItemDropView: NSView {
    var onDragEntered: ((Int) -> Void)?
    var onDragExited: (() -> Void)?
    var onDropURLs: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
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

    // Pass clicks through to NSStatusBarButton
    override func hitTest(_ point: NSPoint) -> NSView? {
        return nil
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let state = AppState()
    private let floatingDrop = FloatingDropPanelController()
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        floatingDrop.onDropURLs = { [weak self] urls in
            Task { @MainActor in
                self?.state.addURLs(urls)
                self?.showPopover()
            }
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "tray.and.arrow.down.fill", accessibilityDescription: "DropKit")
            button.action = #selector(togglePopover(_:))
            button.target = self

            let dropOverlay = StatusItemDropView(frame: button.bounds)
            dropOverlay.autoresizingMask = [.width, .height]
            dropOverlay.onDragEntered = { [weak self] count in
                Task { @MainActor in
                    guard let self, !self.popover.isShown else { return }
                    self.floatingDrop.showNear(
                        statusButton: button,
                        lang: self.state.settings.language,
                        fileCount: count
                    )
                }
            }
            dropOverlay.onDragExited = { [weak self] in
                Task { @MainActor in
                    self?.floatingDrop.shrinkAndScheduleHide(delay: 0.65)
                }
            }
            dropOverlay.onDropURLs = { [weak self] urls in
                Task { @MainActor in
                    self?.floatingDrop.hideImmediately()
                    self?.state.addURLs(urls)
                    self?.showPopover()
                }
            }
            button.addSubview(dropOverlay)
        }

        popover = NSPopover()
        popover.contentSize = NSSize(width: 400, height: 500)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: PopoverView(state: state))

        // ⌥⇧D -> Toggle DropKit Shelf
        GlobalHotKeyManager.shared.register(
            id: 1,
            keyCode: 2, // 'D'
            modifiers: UInt32(optionKey | shiftKey)
        ) { [weak self] in
            Task { @MainActor in
                self?.togglePopover(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        GlobalHotKeyManager.shared.unregisterAll()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        NSApp.activate(ignoringOtherApps: true)
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}

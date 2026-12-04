import AppKit
import SwiftUI
import DropKitCore

@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    private let checker = UpdateChecker(repoSlug: "tugayoktayokay/dropkit", appName: "DropKit")
    private var timer: Timer?

    @Published var availableRelease: ReleaseInfo?
    @Published var isChecking = false
    @Published var isInstalling = false
    @Published var statusMessage: String?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
    }

    private init() {
        scheduleChecks()
    }

    private func scheduleChecks() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.checkForUpdates(silent: true)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdates(silent: true)
            }
        }
    }

    func checkForUpdates(silent: Bool = false) {
        guard !isChecking, !isInstalling else { return }
        isChecking = true
        if !silent { statusMessage = nil }

        let version = currentVersion
        checker.checkForUpdates(currentVersion: version) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.isChecking = false
                switch result {
                case .updateAvailable(let info):
                    self.availableRelease = info
                    self.statusMessage = nil
                case .upToDate(let v):
                    self.availableRelease = nil
                    if !silent {
                        self.statusMessage = "v\(v) ✓"
                    }
                case .failed(let msg):
                    if !silent {
                        self.statusMessage = msg
                    }
                }
            }
        }
    }

    func installAvailableUpdate() {
        guard let release = availableRelease, !isInstalling else { return }
        isInstalling = true
        statusMessage = nil

        checker.downloadAndInstall(release: release) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success:
                    NSApplication.shared.terminate(nil)
                case .failure(let err):
                    self.isInstalling = false
                    self.statusMessage = err.localizedDescription
                }
            }
        }
    }
}

struct UpdateBannerView: View {
    @ObservedObject var manager = UpdateManager.shared
    let isTurkish: Bool

    var body: some View {
        if let release = manager.availableRelease {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(.accentColor)

                VStack(alignment: .leading, spacing: 1) {
                    Text(isTurkish ? "Yeni sürüm hazır: v\(release.version)" : "Update available: v\(release.version)")
                        .font(.system(size: 11, weight: .semibold))
                    if let err = manager.statusMessage, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 9.5))
                            .foregroundColor(.orange)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if manager.isInstalling {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        manager.installAvailableUpdate()
                    } label: {
                        Text(isTurkish ? "Güncelle" : "Update")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.accentColor.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor.opacity(0.3), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }
}

struct UpdateCheckButton: View {
    @ObservedObject var manager = UpdateManager.shared
    let isTurkish: Bool

    var body: some View {
        VStack(spacing: 6) {
            if let release = manager.availableRelease {
                Button {
                    manager.installAvailableUpdate()
                } label: {
                    HStack(spacing: 5) {
                        if manager.isInstalling {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.down.circle.fill")
                        }
                        Text(
                            manager.isInstalling
                                ? (isTurkish ? "İndiriliyor..." : "Installing...")
                                : (isTurkish ? "v\(release.version) Sürümüne Güncelle" : "Update to v\(release.version)")
                        )
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(manager.isInstalling)
            } else {
                Button {
                    manager.checkForUpdates(silent: false)
                } label: {
                    HStack(spacing: 5) {
                        if manager.isChecking {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(
                            manager.isChecking
                                ? (isTurkish ? "Kontrol ediliyor..." : "Checking...")
                                : (isTurkish ? "Güncellemeleri Kontrol Et" : "Check for Updates")
                        )
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(manager.isChecking)
            }

            if let msg = manager.statusMessage, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

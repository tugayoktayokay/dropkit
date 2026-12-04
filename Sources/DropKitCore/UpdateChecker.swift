import Foundation

public struct SemanticVersion: Comparable, Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let core = stripped.split(separator: "-", maxSplits: 1).first.map(String.init) ?? stripped
        let parts = core.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }

        self.major = parts[0]
        self.minor = parts.count > 1 ? parts[1] : 0
        self.patch = parts.count > 2 ? parts[2] : 0
    }

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let releaseName: String
    public let releaseNotes: String
    public let htmlURL: URL
    public let assetDownloadURL: URL?
    public let assetName: String?

    public init(
        version: String,
        tagName: String,
        releaseName: String,
        releaseNotes: String,
        htmlURL: URL,
        assetDownloadURL: URL?,
        assetName: String? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.releaseName = releaseName
        self.releaseNotes = releaseNotes
        self.htmlURL = htmlURL
        self.assetDownloadURL = assetDownloadURL
        self.assetName = assetName
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case updateAvailable(ReleaseInfo)
    case upToDate(currentVersion: String)
    case failed(String)
}

public enum UpdateError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case missingDownloadAsset
    case notRunningFromAppBundle(String)
    case destinationNotWritable
    case extractionFailed
    case invalidAppBundle(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid response from GitHub"
        case .httpStatus(let code): return "HTTP \(code)"
        case .missingDownloadAsset: return "Release archive (.dmg or .zip) not found"
        case .notRunningFromAppBundle(let name): return "App must run from \(name).app to self-update"
        case .destinationNotWritable: return "Application folder is not writable"
        case .extractionFailed: return "Failed to extract update package"
        case .invalidAppBundle(let name): return "Downloaded package does not contain a valid \(name).app"
        }
    }
}

public final class UpdateChecker {
    public let repoSlug: String
    public let appName: String
    public let apiURL: URL
    private let session: URLSession

    public init(
        repoSlug: String,
        appName: String,
        apiURL: URL? = nil,
        session: URLSession? = nil
    ) {
        self.repoSlug = repoSlug
        self.appName = appName
        self.apiURL = apiURL ?? URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest")!
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 120
            self.session = URLSession(configuration: config)
        }
    }

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let assets: [Asset]?
    }

    public static func parseRelease(from data: Data) throws -> ReleaseInfo {
        let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        guard let htmlURL = URL(string: payload.html_url) else {
            throw UpdateError.invalidResponse
        }
        let version = payload.tag_name.hasPrefix("v") || payload.tag_name.hasPrefix("V")
            ? String(payload.tag_name.dropFirst())
            : payload.tag_name

        let assets = payload.assets ?? []
        let chosenAsset =
            assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }) ??
            assets.first(where: { $0.name.lowercased().hasSuffix(".zip") && $0.name.lowercased().contains("arm64") }) ??
            assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })

        return ReleaseInfo(
            version: version,
            tagName: payload.tag_name,
            releaseName: payload.name?.isEmpty == false ? payload.name! : payload.tag_name,
            releaseNotes: payload.body ?? "",
            htmlURL: htmlURL,
            assetDownloadURL: chosenAsset.flatMap { URL(string: $0.browser_download_url) },
            assetName: chosenAsset?.name
        )
    }

    public static func evaluate(currentVersion: String, latest: ReleaseInfo) -> UpdateCheckResult {
        guard let current = SemanticVersion(parsing: currentVersion),
              let remote = SemanticVersion(parsing: latest.version) else {
            return .failed("Unable to parse version")
        }
        if current < remote {
            return .updateAvailable(latest)
        }
        return .upToDate(currentVersion: currentVersion)
    }

    public func checkForUpdates(
        currentVersion: String,
        completion: @escaping (UpdateCheckResult) -> Void
    ) {
        var req = URLRequest(url: apiURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("\(appName)/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failed(error.localizedDescription))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failed(UpdateError.invalidResponse.localizedDescription))
                return
            }
            guard (200...299).contains(http.statusCode), let data else {
                completion(.failed(UpdateError.httpStatus(http.statusCode).localizedDescription))
                return
            }
            do {
                let release = try Self.parseRelease(from: data)
                completion(Self.evaluate(currentVersion: currentVersion, latest: release))
            } catch {
                completion(.failed(error.localizedDescription))
            }
        }.resume()
    }

    /// Downloads the .dmg or .zip release asset, extracts the .app bundle cleanly,
    /// strips quarantine xattrs, preserves/verifies ad-hoc code signature so TCC & capture
    /// stay intact, swaps the bundle atomically, and relaunches the app.
    public func downloadAndInstall(
        release: ReleaseInfo,
        currentAppURL: URL = Bundle.main.bundleURL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let downloadURL = release.assetDownloadURL else {
            completion(.failure(UpdateError.missingDownloadAsset))
            return
        }
        guard currentAppURL.pathExtension == "app" else {
            completion(.failure(UpdateError.notRunningFromAppBundle(appName)))
            return
        }
        let fm = FileManager.default
        let parentDir = currentAppURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parentDir.path) else {
            completion(.failure(UpdateError.destinationNotWritable))
            return
        }

        var req = URLRequest(url: downloadURL)
        req.setValue("\(appName)-Updater", forHTTPHeaderField: "User-Agent")

        let appName = self.appName
        let isDMG = (release.assetName ?? downloadURL.lastPathComponent).lowercased().hasSuffix(".dmg")

        session.downloadTask(with: req) { tempURL, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(UpdateError.httpStatus(http.statusCode)))
                return
            }
            guard let tempURL else {
                completion(.failure(UpdateError.invalidResponse))
                return
            }

            let workDir = fm.temporaryDirectory.appendingPathComponent("\(appName)-update-\(UUID().uuidString)", isDirectory: true)
            let stageDir = workDir.appendingPathComponent("stage", isDirectory: true)

            do {
                try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
                let downloadedFile = workDir.appendingPathComponent(isDMG ? "update.dmg" : "update.zip")
                try fm.moveItem(at: tempURL, to: downloadedFile)

                let stagedAppURL = stageDir.appendingPathComponent("\(appName).app", isDirectory: true)

                if isDMG {
                    let mountPoint = workDir.appendingPathComponent("mnt", isDirectory: true)
                    try fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)

                    let attach = Process()
                    attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                    attach.arguments = ["attach", "-nobrowse", "-readonly", "-mountpoint", mountPoint.path, downloadedFile.path]
                    attach.standardOutput = Pipe()
                    attach.standardError = Pipe()
                    try attach.run()
                    attach.waitUntilExit()
                    guard attach.terminationStatus == 0 else {
                        try? fm.removeItem(at: workDir)
                        completion(.failure(UpdateError.extractionFailed))
                        return
                    }

                    defer {
                        let detach = Process()
                        detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                        detach.arguments = ["detach", "-quiet", "-force", mountPoint.path]
                        detach.standardOutput = Pipe()
                        detach.standardError = Pipe()
                        try? detach.run()
                        detach.waitUntilExit()
                    }

                    let dmgAppURL = mountPoint.appendingPathComponent("\(appName).app", isDirectory: true)
                    let ditto = Process()
                    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    ditto.arguments = [dmgAppURL.path, stagedAppURL.path]
                    ditto.standardOutput = Pipe()
                    ditto.standardError = Pipe()
                    try ditto.run()
                    ditto.waitUntilExit()
                    guard ditto.terminationStatus == 0 else {
                        try? fm.removeItem(at: workDir)
                        completion(.failure(UpdateError.extractionFailed))
                        return
                    }
                } else {
                    let unzip = Process()
                    unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    unzip.arguments = ["-x", "-k", downloadedFile.path, stageDir.path]
                    unzip.standardOutput = Pipe()
                    unzip.standardError = Pipe()
                    try unzip.run()
                    unzip.waitUntilExit()
                    guard unzip.terminationStatus == 0 else {
                        try? fm.removeItem(at: workDir)
                        completion(.failure(UpdateError.extractionFailed))
                        return
                    }
                }

                let execURL = stagedAppURL.appendingPathComponent("Contents/MacOS/\(appName)")
                guard fm.isExecutableFile(atPath: execURL.path) else {
                    try? fm.removeItem(at: workDir)
                    completion(.failure(UpdateError.invalidAppBundle(appName)))
                    return
                }

                // Helper runs detached after current app exits:
                // 1) Atomic swap with rollback on failure
                // 2) Full xattr quarantine strip so Gatekeeper never blocks relaunch
                // 3) Verify existing ad-hoc signature (only re-sign ad-hoc if missing/broken)
                //    so TCC / ScreenCapture / Accessibility stay intact
                // 4) Relaunch cleanly from /Applications/<App>.app
                let helperScript = """
                #!/bin/sh
                PID="$1"
                SRC="$2"
                DST="$3"
                WORKDIR="$4"
                i=0
                while kill -0 "$PID" 2>/dev/null && [ $i -lt 50 ]; do
                    sleep 0.1
                    i=$((i + 1))
                done
                BACKUP="${DST}.old"
                rm -rf "$BACKUP"
                if mv "$DST" "$BACKUP"; then
                    if /usr/bin/ditto "$SRC" "$DST"; then
                        /usr/bin/xattr -cr "$DST" 2>/dev/null || true
                        if ! /usr/bin/codesign --verify --deep --strict "$DST" 2>/dev/null; then
                            /usr/bin/codesign --force --deep --sign - "$DST" 2>/dev/null || true
                        fi
                        rm -rf "$BACKUP"
                    else
                        mv "$BACKUP" "$DST" 2>/dev/null || true
                    fi
                fi
                rm -rf "$WORKDIR"
                /usr/bin/open -a "$DST"
                """

                let scriptURL = workDir.appendingPathComponent("install.sh")
                try helperScript.write(to: scriptURL, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
                launcher.arguments = [scriptURL.path, "\(currentPID)", stagedAppURL.path, currentAppURL.path, workDir.path]
                launcher.standardInput = nil
                launcher.standardOutput = nil
                launcher.standardError = nil
                try launcher.run()

                completion(.success(()))
            } catch {
                try? fm.removeItem(at: workDir)
                completion(.failure(error))
            }
        }.resume()
    }
}

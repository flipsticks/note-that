import AppKit
import Foundation
import Observation

public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: String
    public let title: String
    public let notes: String
    public let htmlURL: URL
    public let assetName: String?
    public let assetDownloadURL: URL?
    public let assetSizeBytes: Int64?

    public init(
        tagName: String,
        version: String,
        title: String,
        notes: String,
        htmlURL: URL,
        assetName: String? = nil,
        assetDownloadURL: URL? = nil,
        assetSizeBytes: Int64? = nil
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.assetName = assetName
        self.assetDownloadURL = assetDownloadURL
        self.assetSizeBytes = assetSizeBytes
    }
}

public enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(ReleaseInfo)
    case downloading(progress: Double, version: String)
    case installing(String)
    case failed(String)
}

/// Checks GitHub Releases for `flipsticks/note-that` and installs lightweight model-free `.app`
/// update zips (migrating any legacy bundled `.gguf` model into Application Support on update).
@MainActor
@Observable
public final class AppUpdater {
    private static let latestReleaseAPI = URL(string: "https://api.github.com/repos/flipsticks/note-that/releases/latest")!
    private static let autoCheckPrefKey = "notethat.autoCheckForUpdates"

    public var state: UpdateState = .idle
    public var autoCheckForUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckForUpdates, forKey: Self.autoCheckPrefKey) }
    }

    public init() {
        self.autoCheckForUpdates = UserDefaults.standard.object(forKey: Self.autoCheckPrefKey) as? Bool ?? true
    }

    public var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "2.3.0"
    }

    public var availableRelease: ReleaseInfo? {
        if case .updateAvailable(let info) = state {
            return info
        }
        return nil
    }

    public var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    // MARK: - Semver Comparison

    nonisolated public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"^[vV]"#, with: "", options: .regularExpression)
                .split(separator: "-", maxSplits: 1)
                .first
                .map(String.init) ?? ""
            return cleaned
                .split(separator: ".")
                .compactMap { Int($0.filter(\.isNumber)) }
        }

        let lhs = parse(candidate)
        let rhs = parse(current)
        let count = max(lhs.count, rhs.count)
        guard count > 0 else { return false }

        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b {
                return a > b
            }
        }
        return false
    }

    // MARK: - Check for Updates

    public func checkForUpdates(silent: Bool = false) async {
        guard !isBusy else { return }
        if !silent {
            state = .checking
        }

        var request = URLRequest(url: Self.latestReleaseAPI)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NoteThat/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                if !silent { state = .failed("Unexpected server response.") }
                return
            }
            guard http.statusCode == 200 else {
                if !silent {
                    state = .failed("GitHub check returned HTTP \(http.statusCode).")
                }
                return
            }

            let decoded = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
            let normalizedVersion = decoded.tagName
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"^[vV]"#, with: "", options: .regularExpression)

            guard let htmlURL = URL(string: decoded.htmlUrl) else {
                if !silent { state = .failed("Invalid release URL.") }
                return
            }

            let chosenAsset = decoded.assets.first(where: { asset in
                let lower = asset.name.lowercased()
                return lower.hasSuffix(".zip") && (lower.contains("note") || lower.contains("update"))
            }) ?? decoded.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })

            let info = ReleaseInfo(
                tagName: decoded.tagName,
                version: normalizedVersion,
                title: decoded.name ?? decoded.tagName,
                notes: decoded.body ?? "",
                htmlURL: htmlURL,
                assetName: chosenAsset?.name,
                assetDownloadURL: chosenAsset.flatMap { URL(string: $0.browserDownloadUrl) },
                assetSizeBytes: chosenAsset?.size
            )

            if Self.isVersion(info.version, newerThan: currentVersion) {
                state = .updateAvailable(info)
            } else if !silent {
                state = .upToDate(currentVersion: currentVersion)
            }
        } catch {
            if !silent {
                state = .failed("Offline or unreachable: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Download, Preserve Offline Model, Swap & Relaunch

    public func installAvailableUpdate() async {
        guard case .updateAvailable(let release) = state else { return }

        if let downloadURL = release.assetDownloadURL {
            await downloadAndInstallZip(release: release, downloadURL: downloadURL)
            return
        }

        if let repoURL = findLocalGitRepoURL() {
            await runLocalGitRebuild(repoURL: repoURL)
            return
        }

        NSWorkspace.shared.open(release.htmlURL)
    }

    public func findLocalGitRepoURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        var cursor = Bundle.main.bundleURL.deletingLastPathComponent()
        for _ in 0..<5 {
            candidates.append(cursor)
            cursor = cursor.deletingLastPathComponent()
        }

        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        candidates.append(home.appendingPathComponent("note-that"))
        candidates.append(home.appendingPathComponent("Developer/note-that"))
        candidates.append(home.appendingPathComponent("Projects/note-that"))
        candidates.append(home.appendingPathComponent("Code/note-that"))

        for dir in candidates {
            let script = dir.appendingPathComponent("scripts/update_and_build.sh")
            if fm.isExecutableFile(atPath: script.path) || fm.fileExists(atPath: script.path) {
                return dir
            }
        }
        return nil
    }

    public func runLocalGitRebuild(repoURL: URL) async {
        let scriptURL = repoURL.appendingPathComponent("scripts/update_and_build.sh")
        state = .installing("Pulling & rebuilding from Git…")

        let exitStatus: Int32 = await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = [scriptURL.path]
            proc.currentDirectoryURL = repoURL
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
                return proc.terminationStatus
            } catch {
                return -1
            }
        }.value

        guard exitStatus == 0 else {
            state = .failed("Local rebuild failed (exit \(exitStatus)). Run scripts/update_and_build.sh in Terminal for details.")
            return
        }

        let builtApp = repoURL.appendingPathComponent("dist/Note That.app")
        if FileManager.default.fileExists(atPath: builtApp.path) {
            NSWorkspace.shared.open(builtApp)
            state = .installing("Relaunching updated app…")
            try? await Task.sleep(for: .milliseconds(450))
            NSApp.terminate(nil)
        } else {
            state = .upToDate(currentVersion: currentVersion)
        }
    }

    private func downloadAndInstallZip(release: ReleaseInfo, downloadURL: URL) async {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("notethat-update-\(UUID().uuidString)", isDirectory: true)
        let zipURL = workDir.appendingPathComponent("update.zip")
        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)

        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            state = .downloading(progress: 0, version: release.version)

            let (bytes, response) = try await URLSession.shared.bytes(from: downloadURL)
            let expectedLength = max(response.expectedContentLength, release.assetSizeBytes ?? -1)

            fm.createFile(atPath: zipURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: zipURL)
            defer { try? handle.close() }

            var buffer = Data()
            buffer.reserveCapacity(65_536)
            var downloaded: Int64 = 0
            var lastReportedPct: Int = -1

            for try await byte in bytes {
                buffer.append(byte)
                downloaded += 1
                if buffer.count >= 65_536 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if expectedLength > 0 {
                        let ratio = min(1.0, Double(downloaded) / Double(expectedLength))
                        let pct = Int(ratio * 100)
                        if pct != lastReportedPct {
                            lastReportedPct = pct
                            state = .downloading(progress: ratio, version: release.version)
                        }
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            try handle.close()

            state = .installing("Unpacking update…")
            let unzipOK = await Self.runProcess(
                executable: "/usr/bin/ditto",
                arguments: ["-xk", zipURL.path, extractDir.path]
            )
            guard unzipOK else {
                state = .failed("Could not extract the downloaded update archive.")
                return
            }

            guard let stagedApp = Self.locateAppBundle(in: extractDir) else {
                state = .failed("Update archive did not contain Note That.app.")
                return
            }

            // Migrate any legacy bundled .gguf models out of the old .app into Application Support
            // so updated .app bundles stay lightweight (~15 MB) while preserving the user's offline model.
            let currentModelsDir = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Models", isDirectory: true)
            if let existingItems = try? fm.contentsOfDirectory(at: currentModelsDir, includingPropertiesForKeys: nil) {
                let ggufs = existingItems.filter { $0.pathExtension.lowercased() == "gguf" }
                if !ggufs.isEmpty {
                    let appSupportModels = LocalLLMWorker.applicationSupportModelsDirectory()
                    try? fm.createDirectory(at: appSupportModels, withIntermediateDirectories: true)
                    var migratedAny = false
                    for gguf in ggufs {
                        let dest = appSupportModels.appendingPathComponent(gguf.lastPathComponent)
                        if !fm.fileExists(atPath: dest.path) {
                            if !migratedAny {
                                state = .installing("Migrating offline AI model to Application Support…")
                                migratedAny = true
                            }
                            try? fm.copyItem(at: gguf, to: dest)
                        }
                    }
                }
            }

            state = .installing("Verifying & signing…")
            _ = await Self.runProcess(
                executable: "/usr/bin/codesign",
                arguments: ["--force", "--deep", "--sign", "-", stagedApp.path]
            )

            let currentBundle = Bundle.main.bundleURL
            guard currentBundle.pathExtension.lowercased() == "app" else {
                NSWorkspace.shared.activateFileViewerSelecting([stagedApp])
                state = .installing("Staged in Finder (not running from .app)")
                return
            }

            let pid = ProcessInfo.processInfo.processIdentifier
            let scriptURL = workDir.appendingPathComponent("relaunch.sh")
            let targetPath = currentBundle.path
            let stagedPath = stagedApp.path
            let backupPath = targetPath + ".old-update-bak"
            let script = """
            #!/usr/bin/env bash
            set -e
            PID="\(pid)"
            while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
            rm -rf "\(backupPath)"
            mv "\(targetPath)" "\(backupPath)"
            if mv "\(stagedPath)" "\(targetPath)"; then
              rm -rf "\(backupPath)"
            else
              mv "\(backupPath)" "\(targetPath)"
            fi
            rm -rf "\(workDir.path)"
            open "\(targetPath)"
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

            state = .installing("Relaunching Note That v\(release.version)…")
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = [scriptURL.path]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()

            try? await Task.sleep(for: .milliseconds(300))
            NSApp.terminate(nil)
        } catch {
            state = .failed("Update failed: \(error.localizedDescription)")
        }
    }

    private static func runProcess(executable: String, arguments: [String]) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
                return proc.terminationStatus == 0
            } catch {
                return false
            }
        }.value
    }

    private static func locateAppBundle(in root: URL) -> URL? {
        let fm = FileManager.default
        if let direct = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            if let exact = direct.first(where: { $0.lastPathComponent == "Note That.app" }) {
                return exact
            }
            if let anyApp = direct.first(where: { $0.pathExtension.lowercased() == "app" }) {
                return anyApp
            }
            for item in direct where item.hasDirectoryPath {
                if let nested = locateAppBundle(in: item) {
                    return nested
                }
            }
        }
        return nil
    }
}

private struct GitHubReleaseDTO: Decodable {
    struct AssetDTO: Decodable {
        let name: String
        let size: Int64
        let browserDownloadUrl: String

        enum CodingKeys: String, CodingKey {
            case name
            case size
            case browserDownloadUrl = "browser_download_url"
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let htmlUrl: String
    let assets: [AssetDTO]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlUrl = "html_url"
        case assets
    }
}

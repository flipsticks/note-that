import AppKit
import Foundation
import Observation

/// Manages optional on-demand downloading, verification, reveal, and deletion of the local
/// Qwen 3 4B GGUF model under `~/Library/Application Support/Note That/Models`.
@MainActor
@Observable
public final class LocalModelManager {
    nonisolated public static let defaultModelFilename = "Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
    nonisolated public static let defaultModelDisplayName = "Qwen 3 4B"
    nonisolated public static let estimatedModelBytes: Int64 = 2_497_281_120
    nonisolated public static let estimatedDownloadSizeLabel = "~2.5 GB"
    nonisolated public static let defaultModelDownloadURL = URL(
        string: "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf"
    )!

    public enum InstallState: Equatable, Sendable {
        case notInstalled
        case downloading(progress: Double, bytesWritten: Int64, totalBytes: Int64)
        case installed(url: URL, sizeBytes: Int64, isManagedDownload: Bool)
        case failed(String)
    }

    public var state: InstallState = .notInstalled
    public var onModelAvailabilityChanged: (@MainActor (Bool) -> Void)?

    private var activeSession: URLSession?
    private var activeTask: URLSessionDownloadTask?
    private var activeDelegate: ModelDownloadDelegate?

    public init() {
        refreshInstalledStatus()
    }

    public var isInstalled: Bool {
        if case .installed = state { return true }
        return false
    }

    public var isDownloading: Bool {
        if case .downloading = state { return true }
        return false
    }

    public var installedModelURL: URL? {
        if case .installed(let url, _, _) = state { return url }
        return nil
    }

    nonisolated public static func managedModelURL() -> URL {
        LocalLLMWorker.applicationSupportModelsDirectory()
            .appendingPathComponent(defaultModelFilename)
    }

    nonisolated public static func hasGGUFMagicHeader(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: 4)) ?? Data()
        return header == Data("GGUF".utf8)
    }

    nonisolated public static func formatByteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useGB]
        return formatter.string(fromByteCount: max(0, bytes))
    }

    public func refreshInstalledStatus() {
        guard !isDownloading else { return }
        let fm = FileManager.default
        if let url = LocalLLMWorker.locateInstalledModelURL() {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let managedDir = LocalLLMWorker.applicationSupportModelsDirectory().standardizedFileURL
            let parentDir = url.deletingLastPathComponent().standardizedFileURL
            let isManaged = (parentDir == managedDir)
            state = .installed(url: url, sizeBytes: size, isManagedDownload: isManaged)
        } else {
            state = .notInstalled
        }
    }

    public func startDownload() {
        guard !isDownloading else { return }
        let fm = FileManager.default
        let modelsDir = LocalLLMWorker.applicationSupportModelsDirectory()
        do {
            try fm.createDirectory(at: modelsDir, withIntermediateDirectories: true)
        } catch {
            state = .failed("Could not create Models folder: \(error.localizedDescription)")
            return
        }

        let destinationURL = Self.managedModelURL()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        config.waitsForConnectivity = true

        let delegate = ModelDownloadDelegate(
            destinationURL: destinationURL,
            estimatedBytes: Self.estimatedModelBytes,
            onProgress: { [weak self] written, total in
                Task { @MainActor [weak self] in
                    guard let self, self.isDownloading else { return }
                    let safeTotal = max(1, total)
                    let ratio = min(1.0, max(0.0, Double(written) / Double(safeTotal)))
                    self.state = .downloading(progress: ratio, bytesWritten: written, totalBytes: safeTotal)
                }
            },
            onFinish: { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.cleanupSession()
                    switch result {
                    case .success(let info):
                        self.state = .installed(url: info.url, sizeBytes: info.sizeBytes, isManagedDownload: true)
                        self.onModelAvailabilityChanged?(true)
                    case .cancelled:
                        self.refreshInstalledStatus()
                    case .failure(let message):
                        self.state = .failed(message)
                    }
                }
            }
        )

        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        let task = session.downloadTask(with: Self.defaultModelDownloadURL)
        self.activeDelegate = delegate
        self.activeSession = session
        self.activeTask = task
        self.state = .downloading(progress: 0, bytesWritten: 0, totalBytes: Self.estimatedModelBytes)
        task.resume()
    }

    public func cancelDownload() {
        activeTask?.cancel()
        cleanupSession()
        refreshInstalledStatus()
    }

    public func deleteDownloadedModel() {
        let fm = FileManager.default
        let managedURL = Self.managedModelURL()
        if fm.fileExists(atPath: managedURL.path) {
            try? fm.removeItem(at: managedURL)
        }
        refreshInstalledStatus()
        onModelAvailabilityChanged?(false)
    }

    public func revealInstalledModelInFinder() {
        let fm = FileManager.default
        if let url = installedModelURL, fm.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let dir = LocalLLMWorker.applicationSupportModelsDirectory()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
        }
    }

    private func cleanupSession() {
        activeTask = nil
        activeSession?.finishTasksAndInvalidate()
        activeSession = nil
        activeDelegate = nil
    }
}

private final class ModelDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum CompletionResult: Sendable {
        case success((url: URL, sizeBytes: Int64))
        case cancelled
        case failure(String)
    }

    private let destinationURL: URL
    private let estimatedBytes: Int64
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onFinish: @Sendable (CompletionResult) -> Void

    private let lock = NSLock()
    private var didFinish = false
    private var lastReportedBytes: Int64 = 0

    init(
        destinationURL: URL,
        estimatedBytes: Int64,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onFinish: @escaping @Sendable (CompletionResult) -> Void
    ) {
        self.destinationURL = destinationURL
        self.estimatedBytes = estimatedBytes
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    private func finishOnce(_ result: CompletionResult) {
        lock.lock()
        guard !didFinish else {
            lock.unlock()
            return
        }
        didFinish = true
        lock.unlock()
        onFinish(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : estimatedBytes
        lock.lock()
        let delta = totalBytesWritten - lastReportedBytes
        let shouldReport = delta >= 2_000_000 || totalBytesWritten >= total
        if shouldReport {
            lastReportedBytes = totalBytesWritten
        }
        lock.unlock()

        if shouldReport {
            onProgress(totalBytesWritten, total)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            finishOnce(.failure("Download server returned HTTP \(http.statusCode)."))
            return
        }

        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: location.path)
        let downloadedSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard downloadedSize >= 50_000_000 else {
            finishOnce(.failure("Downloaded file was unexpectedly small (\(LocalModelManager.formatByteCount(downloadedSize)))."))
            return
        }
        guard LocalModelManager.hasGGUFMagicHeader(at: location) else {
            finishOnce(.failure("Downloaded file is not a valid GGUF model."))
            return
        }

        let modelsDir = destinationURL.deletingLastPathComponent()
        let stagingURL = modelsDir.appendingPathComponent(".\(destinationURL.lastPathComponent).download")
        do {
            try fm.createDirectory(at: modelsDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: stagingURL.path) {
                try fm.removeItem(at: stagingURL)
            }
            do {
                try fm.moveItem(at: location, to: stagingURL)
            } catch {
                try fm.copyItem(at: location, to: stagingURL)
            }

            if fm.fileExists(atPath: destinationURL.path) {
                _ = try fm.replaceItemAt(destinationURL, withItemAt: stagingURL)
            } else {
                try fm.moveItem(at: stagingURL, to: destinationURL)
            }

            let finalAttrs = try? fm.attributesOfItem(atPath: destinationURL.path)
            let finalSize = (finalAttrs?[.size] as? NSNumber)?.int64Value ?? downloadedSize
            finishOnce(.success((url: destinationURL, sizeBytes: finalSize)))
        } catch {
            try? fm.removeItem(at: stagingURL)
            finishOnce(.failure("Could not save model file: \(error.localizedDescription)"))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            finishOnce(.cancelled)
        } else {
            finishOnce(.failure("Download failed: \(error.localizedDescription)"))
        }
    }
}

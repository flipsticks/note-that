import Darwin
import Foundation

public enum LocalLLMWorkerError: LocalizedError {
    case helperNotFound
    case modelNotFound(String)
    case startupFailed(String)
    case inferenceFailed(String)
    case workerClosed

    public var errorDescription: String? {
        switch self {
        case .helperNotFound:
            return "Offline LLM helper binary (notethat-llm) was not found."
        case .modelNotFound(let path):
            return "Offline LLM model file not found at \(path)."
        case .startupFailed(let msg):
            return "Could not start local LLM worker: \(msg)"
        case .inferenceFailed(let msg):
            return "Local LLM inference failed: \(msg)"
        case .workerClosed:
            return "Local LLM worker exited unexpectedly."
        }
    }
}

public struct WorkerInferenceResponse: Equatable, Sendable {
    public let text: String
    public let systemTokens: Int
    public let userTokens: Int
    public let generatedTokens: Int
    public let maxContextTokens: Int

    public init(
        text: String,
        systemTokens: Int,
        userTokens: Int,
        generatedTokens: Int,
        maxContextTokens: Int
    ) {
        self.text = text
        self.systemTokens = systemTokens
        self.userTokens = userTokens
        self.generatedTokens = generatedTokens
        self.maxContextTokens = maxContextTokens
    }
}

/// Manages the crash-isolated `notethat-llm` Metal worker child process over newline-delimited base64 IPC.
/// Keeps the system prompt warm in the KV cache for ~0.8s note distillation while guaranteeing that
/// C++/Metal memory or shutdown issues can never crash the SwiftUI app.
public actor LocalLLMWorker {
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var lineBuffer = Data()

    private var activeModelURL: URL?
    public private(set) var activeContextTokens: Int = 8192
    public private(set) var lastSystemPromptTokens: Int = 0
    private var activeSystemPrompt: String = ""

    public init() {}

    public var isRunning: Bool {
        process?.isRunning == true
    }

    public var loadedModelDisplayName: String? {
        guard let url = activeModelURL else { return nil }
        let stem = url.deletingPathExtension().lastPathComponent
        if stem.lowercased().contains("qwen3-4b-instruct") {
            return "Qwen 3 4B"
        }
        return stem
    }

    public func start(
        modelURL: URL,
        contextTokens: Int,
        systemPrompt: String
    ) async throws {
        if isRunning,
           activeModelURL == modelURL,
           activeContextTokens == contextTokens,
           activeSystemPrompt == systemPrompt {
            return
        }

        stop()

        guard let helperURL = Self.locateHelperBinaryURL() else {
            throw LocalLLMWorkerError.helperNotFound
        }
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw LocalLLMWorkerError.modelNotFound(modelURL.path)
        }

        let clampedCtx = max(512, min(32768, contextTokens))
        let proc = Process()
        proc.executableURL = helperURL
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let threads = max(2, min(6, cores - 2))
        let systemB64 = Data(systemPrompt.utf8).base64EncodedString()
        proc.arguments = [
            "--model", modelURL.path,
            "--ctx", "\(clampedCtx)",
            "--max-tokens", "384",
            "--threads", "\(threads)",
            "--system-b64", systemB64
        ]

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        try proc.run()

        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outPipe.fileHandleForReading
        self.lineBuffer.removeAll(keepingCapacity: true)

        guard let readyLine = await readLineAsync() else {
            stop()
            throw LocalLLMWorkerError.startupFailed("Worker exited before reporting ready.")
        }

        if readyLine == "READY" {
            self.activeContextTokens = clampedCtx
            self.lastSystemPromptTokens = max(120, systemPrompt.count / 4)
        } else if readyLine.hasPrefix("READY ") {
            let parts = readyLine.split(separator: " ")
            if parts.count >= 3,
               let prefTok = Int(parts[1]),
               let actualCtx = Int(parts[2]) {
                self.lastSystemPromptTokens = prefTok
                self.activeContextTokens = actualCtx
            } else {
                self.activeContextTokens = clampedCtx
            }
        } else {
            stop()
            throw LocalLLMWorkerError.startupFailed(readyLine)
        }

        self.activeModelURL = modelURL
        self.activeSystemPrompt = systemPrompt
    }

    public func distill(userPrompt: String) async throws -> String {
        try await distillWithMetrics(userPrompt: userPrompt).text
    }

    public func distillWithMetrics(userPrompt: String) async throws -> WorkerInferenceResponse {
        if !isRunning {
            guard let modelURL = activeModelURL else {
                throw LocalLLMWorkerError.workerClosed
            }
            try await start(
                modelURL: modelURL,
                contextTokens: activeContextTokens,
                systemPrompt: activeSystemPrompt
            )
        }

        guard let stdinHandle else {
            throw LocalLLMWorkerError.workerClosed
        }

        let b64 = Data(userPrompt.utf8).base64EncodedString()
        let command = "DISTILL \(b64)\n"
        try stdinHandle.write(contentsOf: Data(command.utf8))

        guard let responseLine = await readLineAsync() else {
            stop()
            throw LocalLLMWorkerError.workerClosed
        }

        return try parseInferenceResponse(responseLine, fallbackUserChars: userPrompt.count)
    }

    /// Runs a one-shot custom system prompt (e.g. "let's change that" edits or "draw that"); the worker
    /// automatically re-warms the cached `DISTILL` system prompt immediately after responding.
    public func runCustom(systemPrompt: String, userPrompt: String) async throws -> String {
        try await runCustomWithMetrics(systemPrompt: systemPrompt, userPrompt: userPrompt).text
    }

    public func runCustomWithMetrics(
        systemPrompt: String,
        userPrompt: String
    ) async throws -> WorkerInferenceResponse {
        if !isRunning {
            guard let modelURL = activeModelURL else {
                throw LocalLLMWorkerError.workerClosed
            }
            try await start(
                modelURL: modelURL,
                contextTokens: activeContextTokens,
                systemPrompt: activeSystemPrompt
            )
        }

        guard let stdinHandle else {
            throw LocalLLMWorkerError.workerClosed
        }

        let sysB64 = Data(systemPrompt.utf8).base64EncodedString()
        let usrB64 = Data(userPrompt.utf8).base64EncodedString()
        let command = "CUSTOM \(sysB64) \(usrB64)\n"
        try stdinHandle.write(contentsOf: Data(command.utf8))

        guard let responseLine = await readLineAsync() else {
            stop()
            throw LocalLLMWorkerError.workerClosed
        }

        return try parseInferenceResponse(responseLine, fallbackUserChars: userPrompt.count)
    }

    private func parseInferenceResponse(
        _ responseLine: String,
        fallbackUserChars: Int
    ) throws -> WorkerInferenceResponse {
        if responseLine.hasPrefix("OKM ") {
            let parts = responseLine.split(separator: " ", maxSplits: 5)
            if parts.count == 6,
               let sysTok = Int(parts[1]),
               let usrTok = Int(parts[2]),
               let genTok = Int(parts[3]),
               let ctxTok = Int(parts[4]),
               let decodedData = Data(base64Encoded: String(parts[5])),
               let text = String(data: decodedData, encoding: .utf8) {
                return WorkerInferenceResponse(
                    text: text,
                    systemTokens: sysTok,
                    userTokens: usrTok,
                    generatedTokens: genTok,
                    maxContextTokens: ctxTok
                )
            }
            throw LocalLLMWorkerError.inferenceFailed("Malformed OKM response from worker.")
        }

        if responseLine.hasPrefix("OK ") {
            let payload = String(responseLine.dropFirst(3))
            guard let decodedData = Data(base64Encoded: payload),
                  let text = String(data: decodedData, encoding: .utf8) else {
                throw LocalLLMWorkerError.inferenceFailed("Invalid UTF-8 response from worker.")
            }
            return WorkerInferenceResponse(
                text: text,
                systemTokens: lastSystemPromptTokens,
                userTokens: max(1, fallbackUserChars / 4),
                generatedTokens: max(1, text.count / 4),
                maxContextTokens: activeContextTokens
            )
        }

        throw LocalLLMWorkerError.inferenceFailed(responseLine)
    }

    public func stop() {
        if let stdin = stdinHandle {
            try? stdin.write(contentsOf: Data("QUIT\n".utf8))
            try? stdin.close()
        }
        if let stdout = stdoutHandle {
            try? stdout.close()
        }
        if let proc = process {
            if proc.isRunning {
                proc.terminate()
            }
        }
        process = nil
        stdinHandle = nil
        stdoutHandle = nil
        lineBuffer.removeAll(keepingCapacity: false)
    }

    /// Synchronous shutdown helper safe to invoke from `NSApplication.willTerminateNotification`.
    public nonisolated static func terminateProcessSync(_ proc: Process?) {
        guard let proc, proc.isRunning else { return }
        proc.terminate()
    }

    // MARK: - Line Reader (Off-actor blocking read wrapped cleanly)

    private func readLineAsync() async -> String? {
        guard let handle = stdoutHandle else { return nil }
        let fd = handle.fileDescriptor
        let existing = lineBuffer
        let (line, remainder) = await Task.detached(priority: .userInitiated) { () -> (String?, Data) in
            var buf = existing
            let newline = UInt8(ascii: "\n")
            var tmp = [UInt8](repeating: 0, count: 4096)

            while true {
                if let nlIdx = buf.firstIndex(of: newline) {
                    let lineData = buf[..<nlIdx]
                    let rest = Data(buf[buf.index(after: nlIdx)...])
                    let str = String(data: lineData, encoding: .utf8)?
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                    return (str, rest)
                }

                let bytesRead = Darwin.read(fd, &tmp, tmp.count)
                if bytesRead > 0 {
                    buf.append(contentsOf: tmp[0..<bytesRead])
                } else if bytesRead == 0 {
                    if !buf.isEmpty {
                        let str = String(data: buf, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        return (str, Data())
                    }
                    return (nil, Data())
                } else {
                    if errno == EINTR { continue }
                    return (nil, Data())
                }
            }
        }.value

        self.lineBuffer = remainder
        return line
    }

    // MARK: - Resource Discovery

    public static func locateHelperBinaryURL() -> URL? {
        let fm = FileManager.default
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let bundleHelper = execDir
                .deletingLastPathComponent()
                .appendingPathComponent("Helpers/notethat-llm")
            if fm.isExecutableFile(atPath: bundleHelper.path) {
                return bundleHelper
            }
        }

        let cwdHelper = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("Helpers/notethat-llm")
        if fm.isExecutableFile(atPath: cwdHelper.path) {
            return cwdHelper
        }

        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            var dir = execDir
            for _ in 0..<6 {
                let candidate = dir.appendingPathComponent("Helpers/notethat-llm")
                if fm.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
                dir = dir.deletingLastPathComponent()
            }
        }

        return nil
    }

    public static func applicationSupportModelsDirectory() -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Note That", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    public static func locateInstalledModelURL() -> URL? {
        let fm = FileManager.default
        let preferredNames = [
            "Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
            "qwen2.5-3b-instruct-q4_k_m.gguf"
        ]

        // 1. User-downloaded model in ~/Library/Application Support/Note That/Models
        let appSupportModels = applicationSupportModelsDirectory()
        for name in preferredNames {
            let candidate = appSupportModels.appendingPathComponent(name)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }

        // 2. Legacy bundled model inside the .app bundle
        if let resourceURL = Bundle.main.resourceURL {
            for name in preferredNames {
                let c1 = resourceURL.appendingPathComponent("Models/\(name)")
                if fm.fileExists(atPath: c1.path) { return c1 }
                let c2 = resourceURL.appendingPathComponent(name)
                if fm.fileExists(atPath: c2.path) { return c2 }
            }
        }

        // 3. Local dev checkout / swift test models directory
        let cwdModels = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("models")
        for name in preferredNames {
            let candidate = cwdModels.appendingPathComponent(name)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }

        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            var dir = execDir
            for _ in 0..<6 {
                for name in preferredNames {
                    let candidate = dir.appendingPathComponent("models/\(name)")
                    if fm.fileExists(atPath: candidate.path) { return candidate }
                }
                dir = dir.deletingLastPathComponent()
            }
        }

        return nil
    }

    public static func locateBundledModelURL() -> URL? {
        locateInstalledModelURL()
    }
}

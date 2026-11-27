import Foundation

/// Fetches the German Phonon model into `~/Library/Phonon/models`.
///
/// The model is gated on Hugging Face (CC BY-NC 4.0, terms must be accepted
/// there) and needs an access token for the one-time download. The token is
/// read from `HF_TOKEN` or the saved Hugging Face login and handed ONLY to the
/// download process, never stored by this app. After the download the server
/// starts from a pinned commit and needs neither token nor network.
@MainActor
final class ModelManager: ObservableObject {
    @Published private(set) var isDownloading = false
    @Published private(set) var lastError: String?

    private let log: LogStore

    init(log: LogStore) {
        self.log = log
    }

    enum ModelError: LocalizedError {
        case noToken
        case failed(Int32, String)

        var errorDescription: String? {
            switch self {
            case .noToken:
                return "Kein Hugging-Face-Token gefunden. Das Modell ist zugangsbeschränkt: Bedingungen auf "
                    + "\(BundledRuntime.modelPage) akzeptieren und ein Lese-Token speichern (siehe README)."
            case .failed(let code, let hint):
                return "Modell-Download fehlgeschlagen (Exit \(code))." + hint
            }
        }
    }

    /// Download the model unless it is already complete in the cache.
    func ensureModel(progress: @MainActor (String) -> Void) async throws {
        lastError = nil
        if BundledRuntime.isModelInstalled { return }
        guard let token = BundledRuntime.huggingFaceToken() else {
            let error = ModelError.noToken
            lastError = error.errorDescription
            log.appendSystem(error.errorDescription ?? "")
            throw error
        }
        isDownloading = true
        defer { isDownloading = false }
        progress("Lade Phonon-Modell (~120 MB)…")
        try? FileManager.default.createDirectory(at: BundledRuntime.modelsDirectory, withIntermediateDirectories: true)
        log.appendSystem("Lade \(BundledRuntime.modelRepo) von Hugging Face…")

        var environment = BundledRuntime.childEnvironment()
        environment["HF_TOKEN"] = token

        let (code, output) = try await run(BundledRuntime.venvPythonURL,
                                           BundledRuntime.prepareArguments(), environment: environment)
        guard code == 0, BundledRuntime.isModelInstalled else {
            let hint = output.contains("GatedRepo") || output.contains("Forbidden")
                ? " Zugriff verweigert: Bedingungen auf \(BundledRuntime.modelPage) akzeptieren und prüfen, dass das Token „Read“-Rechte hat."
                : " Details im Protokoll."
            let error = ModelError.failed(code, hint)
            lastError = error.errorDescription
            log.appendSystem(error.errorDescription ?? "")
            throw error
        }
        log.appendSystem("Modell geladen (Revision \(BundledRuntime.modelRevision ?? "?"))")
    }

    /// Run a process, streaming combined output into the log; returns the exit
    /// code and the collected output (to recognise a refused download).
    private func run(_ executable: URL, _ args: [String], environment: [String: String]) async throws -> (Int32, String) {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = args
        proc.environment = environment

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        let collected = Collector()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            guard let text = String(data: data, encoding: .utf8) else { return }
            collected.append(text)
            Task { @MainActor [weak self] in self?.log.append(text) }
        }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Int32, String), Error>) in
            proc.terminationHandler = { [weak self] p in
                pipe.fileHandleForReading.readabilityHandler = nil
                let rest = pipe.fileHandleForReading.availableData
                if !rest.isEmpty, let text = String(data: rest, encoding: .utf8) {
                    collected.append(text)
                    Task { @MainActor [weak self] in self?.log.append(text) }
                }
                cont.resume(returning: (p.terminationStatus, collected.text))
            }
            do { try proc.run() } catch { cont.resume(throwing: error) }
        }
    }
}

/// Thread-safe text buffer for the output of the download process.
private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""
    func append(_ s: String) { lock.lock(); buffer += s; lock.unlock() }
    var text: String { lock.lock(); defer { lock.unlock() }; return buffer }
}

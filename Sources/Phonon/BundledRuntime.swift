import Foundation

/// Resolves the bundled CPython runtime, the per-user data folder and builds
/// the command line for the Phonon Wyoming server (`Server/phonon_wyoming.py`).
///
/// Layout produced by `Scripts/bundle-runtime.sh` (embedded in the `.app`):
/// ```
/// Runtime/python/bin/python3        # relocatable CPython 3.14 (arm64)
/// Runtime/python/lib/python3.14/    # standard library
/// Server/phonon_wyoming.py          # the Wyoming server (copied by make-app.sh)
/// ```
/// In a packaged `.app` these live under `Contents/Resources`; during
/// `swift run` we fall back to `<packageRoot>`. Overridable with
/// `PHONON_RUNTIME_DIR` (the folder containing `python/`).
///
/// Everything the app writes lives in ONE folder, `~/Library/Phonon`:
/// ```
/// ~/Library/Phonon/venv/     virtualenv with ptts + wyoming (created on first launch)
/// ~/Library/Phonon/models/   Hugging Face cache (HF_HOME) with the Phonon model
/// ~/Library/Phonon/logs/     phonon.log
/// ```
enum BundledRuntime {

    enum RuntimeError: LocalizedError {
        case pythonMissing(String)
        case packagesMissing
        case scriptMissing(String)

        var errorDescription: String? {
            switch self {
            case .pythonMissing(let path):
                return "Gebündeltes Python fehlt unter \(path). Scripts/bundle-runtime.sh ausführen."
            case .packagesMissing:
                return "ptts und wyoming sind noch nicht in der Python-Umgebung installiert."
            case .scriptMissing(let path):
                return "Server-Skript fehlt unter \(path)."
            }
        }
    }

    // MARK: - Bundled resources (read-only, inside the .app)

    /// `<packageRoot>` when running via `swift run`, derived from this file's location.
    private static var packageRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Phonon
            .deletingLastPathComponent()   // Sources
            .deletingLastPathComponent()   // <packageRoot>
    }

    /// Root directory containing `python/`.
    static var runtimeRoot: URL {
        if let override = ProcessInfo.processInfo.environment["PHONON_RUNTIME_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("Runtime", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("python").path) {
                return bundled
            }
        }
        return packageRoot.appendingPathComponent("Runtime", isDirectory: true)
    }

    static var bundledPythonURL: URL {
        runtimeRoot.appendingPathComponent("python/bin/python3")
    }

    /// The Wyoming server script.
    static var serverScriptURL: URL {
        if let resources = Bundle.main.resourceURL {
            let bundled = resources.appendingPathComponent("Server/phonon_wyoming.py")
            if FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        }
        return packageRoot.appendingPathComponent("Server/phonon_wyoming.py")
    }

    // MARK: - Per-user data folder (writable, outside the .app)

    /// `~/Library/Phonon` — the single folder holding venv, model and logs.
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return base.appendingPathComponent("Phonon", isDirectory: true)
    }

    static var venvRoot: URL { supportDirectory.appendingPathComponent("venv", isDirectory: true) }
    static var modelsDirectory: URL { supportDirectory.appendingPathComponent("models", isDirectory: true) }
    static var logsDirectory: URL { supportDirectory.appendingPathComponent("logs", isDirectory: true) }

    static var venvPythonURL: URL { venvRoot.appendingPathComponent("bin/python") }

    // MARK: - Version helpers

    static func pythonMinorName(under root: URL) -> String? {
        let lib = root.appendingPathComponent("lib")
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: lib.path)) ?? []
        return entries.first { $0.hasPrefix("python3.") }
    }

    static var bundledPythonMinor: String? {
        pythonMinorName(under: runtimeRoot.appendingPathComponent("python"))
    }

    static var venvPythonMinor: String? {
        pythonMinorName(under: venvRoot)
    }

    static var venvSitePackagesURL: URL? {
        guard let minor = venvPythonMinor else { return nil }
        return venvRoot.appendingPathComponent("lib/\(minor)/site-packages", isDirectory: true)
    }

    /// pip packages the server needs (`ptts` = the Phonon runtime).
    static let pipPackages = ["ptts", "wyoming"]

    /// Installed version of a package, read from its `<module>-<version>.dist-info`
    /// directory name in site-packages (no interpreter launch needed).
    static func installedVersion(module: String) -> String? {
        guard let site = venvSitePackagesURL,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: site.path) else { return nil }
        guard let info = entries.first(where: {
            $0.hasPrefix("\(module)-") && $0.hasSuffix(".dist-info")
        }) else { return nil }
        let version = info.dropFirst("\(module)-".count).dropLast(".dist-info".count)
        return version.isEmpty ? nil : String(version)
    }

    static var installedPhononVersion: String? { installedVersion(module: "ptts") }
    static var arePackagesInstalled: Bool {
        installedVersion(module: "ptts") != nil && installedVersion(module: "wyoming") != nil
    }

    // MARK: - Model

    /// The German Phonon model. Gated on Hugging Face (terms must be accepted),
    /// licence CC BY-NC 4.0.
    static let modelRepo = "gradium/phonon-40m-de"
    static let modelPage = "https://huggingface.co/gradium/phonon-40m-de"

    private static var modelSnapshotsDirectory: URL {
        modelsDirectory.appendingPathComponent("hub/models--gradium--phonon-40m-de/snapshots", isDirectory: true)
    }

    /// Commit hash of the downloaded model, or nil if none is complete. The
    /// server is started with `hf://repo@<hash>`: that loads from the cache
    /// without asking the Hub, so it needs neither network nor token.
    static var modelRevision: String? {
        let fm = FileManager.default
        let snaps = (try? fm.contentsOfDirectory(atPath: modelSnapshotsDirectory.path)) ?? []
        return snaps.sorted().last { snap in
            let dir = modelSnapshotsDirectory.appendingPathComponent(snap)
            return fm.fileExists(atPath: dir.appendingPathComponent("config.json").path)
                && fm.fileExists(atPath: dir.appendingPathComponent("tokenizer.json").path)
        }
    }

    static var isModelInstalled: Bool { modelRevision != nil }

    /// Where `hf auth login` (and the README's one-liner) keeps the token.
    static var huggingFaceTokenFile: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".cache/huggingface/token")
    }

    /// Token for the one-time model download: `HF_TOKEN` from the environment,
    /// else the saved login. Only ever handed to the download process.
    static func huggingFaceToken() -> String? {
        if let env = ProcessInfo.processInfo.environment["HF_TOKEN"], !env.isEmpty { return env }
        guard let raw = try? String(contentsOf: huggingFaceTokenFile, encoding: .utf8) else { return nil }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    // MARK: - Launch

    static func validate() throws {
        guard FileManager.default.isExecutableFile(atPath: bundledPythonURL.path) else {
            throw RuntimeError.pythonMissing(bundledPythonURL.path)
        }
        guard FileManager.default.isExecutableFile(atPath: venvPythonURL.path), arePackagesInstalled else {
            throw RuntimeError.packagesMissing
        }
        guard FileManager.default.fileExists(atPath: serverScriptURL.path) else {
            throw RuntimeError.scriptMissing(serverScriptURL.path)
        }
    }

    @MainActor
    static func uri(for settings: AppSettings) -> String {
        "tcp://\(settings.bindAddress):\(settings.port)"
    }

    /// Environment for the Python child processes. `HF_HOME` keeps the model
    /// inside `~/Library/Phonon/models`; no token here.
    static func childEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let venvBin = venvPythonURL.deletingLastPathComponent().path
        environment["PATH"] = venvBin + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        environment["PYTHONUNBUFFERED"] = "1"
        environment["HF_HOME"] = modelsDirectory.path
        environment.removeValue(forKey: "HF_TOKEN")
        return environment
    }

    /// Arguments passed to `venvPythonURL` to run the server.
    @MainActor
    static func arguments(for settings: AppSettings, revision: String) -> [String] {
        var args = ["-u", serverScriptURL.path,
                    "--uri", uri(for: settings),
                    "--model", "hf://\(modelRepo)@\(revision)",
                    "--lang", "de",
                    "--voice", settings.voice,
                    "--duration-delta", String(format: "%.2f", settings.durationDelta)]
        if settings.verbose { args.append("--debug") }
        return args
    }

    /// Arguments for the one-time download: load the model, then exit.
    static func prepareArguments() -> [String] {
        ["-u", serverScriptURL.path, "--model", "hf://\(modelRepo)", "--lang", "de", "--prepare"]
    }
}

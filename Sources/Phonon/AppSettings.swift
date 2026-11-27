import Foundation

/// User-facing configuration, persisted in `UserDefaults`.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    /// Default Wyoming port for this server. 10200 is the usual Wyoming TTS port, so a
    /// second TTS server can run alongside; 10300 is Wyoming-Whisper's.
    static let defaultPort = 10210
    static let defaultVoice = "default"

    static let loopbackAddress = "127.0.0.1"
    static let anyAddress = "0.0.0.0"

    /// TCP port the server listens on (passed as `--uri tcp://<bind>:<port>`).
    @Published var port: Int { didSet { defaults.set(port, forKey: Keys.port) } }
    /// Loopback is enough when Home Assistant runs on the same Mac; `0.0.0.0`
    /// makes it reachable from the LAN (no authentication!).
    @Published var bindAddress: String { didSet { defaults.set(bindAddress, forKey: Keys.bindAddress) } }
    /// Default voice name ("default" = the model's own voice).
    @Published var voice: String { didSet { defaults.set(voice, forKey: Keys.voice) } }
    /// Speaking rate offset: negative = faster, positive = slower (0 = as trained).
    @Published var durationDelta: Double { didSet { defaults.set(durationDelta, forKey: Keys.durationDelta) } }
    @Published var verbose: Bool { didSet { defaults.set(verbose, forKey: Keys.verbose) } }
    @Published var autoRestart: Bool { didSet { defaults.set(autoRestart, forKey: Keys.autoRestart) } }
    /// Start the service as soon as the app launches (and so at login).
    @Published var startOnLaunch: Bool { didSet { defaults.set(startOnLaunch, forKey: Keys.startOnLaunch) } }

    /// The first launch registers the app as a login item once; afterwards the
    /// menu toggle rules.
    var didOfferLoginItem: Bool {
        get { defaults.bool(forKey: Keys.didOfferLoginItem) }
        set { defaults.set(newValue, forKey: Keys.didOfferLoginItem) }
    }

    private init() {
        port = (defaults.object(forKey: Keys.port) as? Int) ?? AppSettings.defaultPort
        bindAddress = defaults.string(forKey: Keys.bindAddress) ?? AppSettings.loopbackAddress
        voice = defaults.string(forKey: Keys.voice) ?? AppSettings.defaultVoice
        durationDelta = (defaults.object(forKey: Keys.durationDelta) as? Double) ?? 0
        verbose = (defaults.object(forKey: Keys.verbose) as? Bool) ?? false
        autoRestart = (defaults.object(forKey: Keys.autoRestart) as? Bool) ?? true
        startOnLaunch = (defaults.object(forKey: Keys.startOnLaunch) as? Bool) ?? true
    }

    /// Compare dotted version strings. True if `candidate` is strictly newer.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: ".").map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private enum Keys {
        static let port = "server.port"
        static let bindAddress = "server.bindAddress"
        static let voice = "server.voice"
        static let durationDelta = "server.durationDelta"
        static let verbose = "server.verbose"
        static let autoRestart = "server.autoRestart"
        static let startOnLaunch = "server.startOnLaunch"
        static let didOfferLoginItem = "app.didOfferLoginItem"
    }
}

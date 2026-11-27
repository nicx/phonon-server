import SwiftUI
import AppKit

/// The menu shown when the user clicks the menu-bar icon.
struct MenuContentView: View {
    @EnvironmentObject var app: AppEnvironment
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var server: ServerController
    @EnvironmentObject var models: ModelManager
    @EnvironmentObject var loginItem: LoginItemManager
    @EnvironmentObject var log: LogStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(statusLine)
        Text(detailLine).font(.caption)
        if let err = models.lastError {
            Text(err).font(.caption)
        }

        Divider()

        Button("Starten") { server.start() }
            .disabled(server.status.isActive)
        Button("Stoppen") { server.stop() }
            .disabled(!server.status.isActive)
        Button("Neu starten") { server.restart() }
            .disabled(!server.status.isActive)

        Divider()

        Menu("Stimme") {
            ForEach(VoiceCatalog.german) { voice in
                Button {
                    app.selectVoice(voice)
                } label: {
                    Text(voiceLabel(voice))
                }
            }
        }

        Divider()

        Button("Protokoll anzeigen…") { openWindow(id: "logs"); NSApp.activate(ignoringOtherApps: true) }
        Button("Protokolldatei öffnen") { NSWorkspace.shared.open(log.logFileURL) }
        Button("Datenordner im Finder zeigen") { NSWorkspace.shared.open(BundledRuntime.supportDirectory) }

        Divider()

        Toggle("Beim Anmelden starten", isOn: Binding(
            get: { loginItem.isEnabled },
            set: { loginItem.setEnabled($0) }
        ))

        // Not `SettingsLink`: as an accessory app (LSUIElement) we are not
        // activated by opening a window, so the settings window would appear
        // behind whatever the user is looking at. Activate first, then open.
        Button("Einstellungen…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }

        Divider()

        Button("Phonon beenden") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func voiceLabel(_ voice: Voice) -> String {
        let mark = voice.id == settings.voice ? "✓ " : "    "
        return "\(mark)\(VoiceCatalog.displayName(voice.id)) · \(voice.note)"
    }

    private var statusLine: String {
        switch server.status {
        case .stopped: return "Phonon gestoppt"
        case .installing(let message): return message
        case .starting: return "Phonon startet…"
        case .stopping: return "Phonon stoppt…"
        case .crashed(let reason): return "Phonon abgestürzt (\(reason))"
        case .running:
            let uptime = server.uptimeDescription.map { " · seit \($0)" } ?? ""
            return "Phonon läuft · \(settings.bindAddress):\(settings.port)\(uptime)"
        }
    }

    private var detailLine: String {
        let voice = VoiceCatalog.displayName(server.runningVoice ?? settings.voice)
        let version = server.detectedVersion.map { "ptts \($0)" } ?? "ptts nicht installiert"
        return "\(version) · Stimme \(voice)"
    }
}

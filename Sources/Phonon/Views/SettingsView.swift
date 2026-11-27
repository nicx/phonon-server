import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            ServerSettingsTab()
                .tabItem { Label("Dienst", systemImage: "waveform") }
            VoicesSettingsTab()
                .tabItem { Label("Stimmen", systemImage: "person.wave.2") }
            GeneralSettingsTab()
                .tabItem { Label("Allgemein", systemImage: "gearshape") }
        }
        .frame(width: 520)
        .padding()
    }
}

// MARK: - Dienst

private struct ServerSettingsTab: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var server: ServerController

    var body: some View {
        Form {
            Section {
                TextField("Port", value: $settings.port, format: .number.grouping(.never))
                Picker("Erreichbar für", selection: $settings.bindAddress) {
                    Text("Nur diesen Mac (127.0.0.1)").tag(AppSettings.loopbackAddress)
                    Text("Alle Geräte im Netz (0.0.0.0)").tag(AppSettings.anyAddress)
                }
                Toggle("Dienst beim Start der App starten", isOn: $settings.startOnLaunch)
                Toggle("Bei Absturz automatisch neu starten", isOn: $settings.autoRestart)
                Toggle("Ausführliches Protokoll (--debug)", isOn: $settings.verbose)
            } footer: {
                Text("Standard ist Port \(String(AppSettings.defaultPort)). „Nur diesen Mac“ genügt, wenn Home Assistant auf demselben Mac läuft. Der Dienst hat keine Authentifizierung.")
            }

            Section {
                HStack {
                    Text("schneller")
                    Slider(value: $settings.durationDelta, in: -0.3...0.3, step: 0.05)
                    Text("langsamer")
                }
                HStack {
                    Text("Sprechtempo: \(tempoText)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if settings.durationDelta != 0 {
                        Button("Zurücksetzen") { settings.durationDelta = 0 }.controlSize(.small)
                    }
                }
            } header: {
                Text("Sprechtempo")
            }

            Section {
                HStack {
                    Text("Änderungen werden beim nächsten Start wirksam.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Übernehmen & neu starten") { server.restart() }
                        .disabled(!server.status.isActive)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var tempoText: String {
        let d = settings.durationDelta
        if d == 0 { return "wie trainiert" }
        return String(format: "%+.2f (%@)", d, d < 0 ? "schneller" : "langsamer")
    }
}

// MARK: - Stimmen

private struct VoicesSettingsTab: View {
    @EnvironmentObject var app: AppEnvironment
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                ForEach(VoiceCatalog.german) { voice in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(VoiceCatalog.displayName(voice.id))
                                .fontWeight(voice.id == settings.voice ? .semibold : .regular)
                            Text(voice.note).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if voice.id == settings.voice {
                            Text("aktiv").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Button("Verwenden") { app.selectVoice(voice) }
                        }
                    }
                }
            } footer: {
                Text("Die Stimmen stammen aus dem Phonon-Katalog (gradium/phonon-voices) und werden vom Dienst beim ersten Gebrauch automatisch geladen (wenige MB). Die Tonlage wurde an den Aufnahmen gemessen, nicht aus Namen abgeleitet. Home Assistant kann die Stimme pro Ansage auch selbst wählen.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Allgemein

private struct GeneralSettingsTab: View {
    @EnvironmentObject var app: AppEnvironment
    @EnvironmentObject var server: ServerController
    @EnvironmentObject var env: EnvironmentManager
    @EnvironmentObject var models: ModelManager
    @EnvironmentObject var loginItem: LoginItemManager
    @State private var latest: String?
    @State private var checking = false

    var body: some View {
        Form {
            Section("Start") {
                Toggle("Beim Anmelden starten", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem.setEnabled($0) }
                ))
                if let err = loginItem.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Phonon-Laufzeit (ptts)") {
                LabeledContent("Installiert", value: server.detectedVersion ?? "–")
                LabeledContent("Aktuell auf PyPI", value: checking ? "prüfe…" : (latest ?? "–"))
                HStack {
                    Button("Nach Update suchen") {
                        checking = true
                        Task { latest = await env.latestPhononVersion(); checking = false }
                    }
                    Button(env.isWorking ? "Aktualisiere…" : "Aktualisieren") { app.updateRuntime() }
                        .disabled(env.isWorking || !isUpdateAvailable)
                    Spacer()
                }
                if let err = env.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }

            Section {
                LabeledContent("Modell", value: BundledRuntime.isModelInstalled ? "geladen" : "noch nicht geladen")
                if let revision = BundledRuntime.modelRevision {
                    LabeledContent("Revision", value: String(revision.prefix(10)))
                }
                Button("Modellseite öffnen") { NSWorkspace.shared.open(URL(string: BundledRuntime.modelPage)!) }
                if let err = models.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Sprachmodell")
            } footer: {
                Text("Das deutsche Phonon-Modell steht unter CC BY-NC 4.0 (nicht kommerziell) und ist auf Hugging Face zugangsbeschränkt. Für den einmaligen Download braucht die App ein Lese-Token im gespeicherten Hugging-Face-Login; es wird nur an den Download-Prozess übergeben und nicht gespeichert.")
            }

            Section("Speicherort") {
                LabeledContent("Daten, Modell, Protokoll") {
                    Button(BundledRuntime.supportDirectory.path) {
                        NSWorkspace.shared.open(BundledRuntime.supportDirectory)
                    }
                    .buttonStyle(.link)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var isUpdateAvailable: Bool {
        guard let latest, let current = server.detectedVersion else { return false }
        return AppSettings.isNewer(latest, than: current)
    }
}

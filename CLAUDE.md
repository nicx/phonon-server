# Phonon macOS Menüleisten-App — Project Guide

## Was das ist

Native macOS-Menüleisten-App (SwiftUI `MenuBarExtra`, Swift Package Manager), die einen
**Wyoming-TTS-Server für Gradium Phonon** (`ptts`) als überwachten Python-Subprozess betreibt —
für Home-Assistant-Sprachausgabe, ohne Docker. **Unabhängig** vom piper-server: eigenes
Repo, eigener Datenordner, eigener Port, kein gemeinsamer Code zur Laufzeit. (Das Swift-Gerüst
stammt als Kopie aus der Klonfamilie esphome/piper-server; bei Problemen dort zuerst greppen.)

**Autor:** nicx (25152397+nicx@users.noreply.github.com). Bei öffentlichem Repo: keine IPs,
Hostnamen, Entity-IDs, Mailadressen, Tokens oder Benutzerpfade committen.

## Architektur

- Nur **CPython 3.14** wird gebündelt (`Scripts/bundle-runtime.sh`, `PY_VERSION=3.14.6`).
  `ptts` hat ein cp39-abi3-arm64-Wheel, `wyoming` ist reines Python.
- Beim ersten Start: venv + `pip install ptts wyoming` nach `~/Library/Phonon/venv`
  (`EnvironmentManager`).
- **Alles in einem Ordner** `~/Library/Phonon/{venv,models,logs}`; `HF_HOME` zeigt auf `models`.
- `Server/phonon_wyoming.py` wird von `make-app.sh` nach `Contents/Resources/Server` kopiert
  und mit dem venv-Python gestartet: `python -u phonon_wyoming.py --uri tcp://<bind>:<port>
  --model hf://gradium/phonon-40m-de@<revision> --lang de --voice <name> --duration-delta <x>`.
  Port 10210 (frei geprüft; 10200 ist der übliche Wyoming-TTS-Port, 10300 Whisper), Bind
  standardmäßig `127.0.0.1`.
- **Modell gated** (CC BY-NC 4.0): `ModelManager` lädt es einmalig mit `--prepare` (Skript lädt das
  Modell und beendet sich). Das Token kommt aus `HF_TOKEN` bzw. `~/.cache/huggingface/token`
  und wird NUR an den Download-Prozess gereicht (`childEnvironment()` entfernt `HF_TOKEN`).
  Danach startet der Server mit gepinnter Revision (`@<commit>` aus dem Snapshot-Ordner) und
  braucht weder Token noch Netz für das Modell. Ohne Pin fragt ptts bei jedem Start den Hub.
- Stimmen: `ptts.catalog_voices()` (Katalog gradium/phonon-voices, öffentlich) liefert die
  deutschen Namen, Fallback-Liste im Skript. Katalogstimmen lädt ptts beim ersten Gebrauch selbst
  nach; eine unbekannte Stimme fällt auf die Standardstimme zurück. Die Tonlagen-Hinweise in
  `Voices.swift` sind GEMESSEN (Median-F0 der Ausgabe), nicht aus Namen geraten.
- `ServerController`: Status `running` erst, wenn der Port Verbindungen annimmt. Verwaiste
  Instanz wird per Port-Bind-Probe + `lsof` + Kommandozeilen-Prüfung übernommen.
- Das Skript liefert 24 kHz/16 bit/mono, `supports_synthesize_streaming=False`, Sprache `de_DE`.
- Erster Start registriert die App einmalig als Anmeldeobjekt (`didOfferLoginItem`).
- Bundle-ID `com.nicx.phonon-server`. Runtime-Override-Env: `PHONON_RUNTIME_DIR`.

## Bauen

```bash
./Scripts/bundle-runtime.sh                               # einmalig / bei Python-Update
CODESIGN_IDENTITY="nicx Selfsign" ./Scripts/make-app.sh   # NIE ad-hoc
```

- `make-app.sh` pinnt `SDKROOT` auf `MacOSX26.sdk` (Beta-SDK 27 ohne SwiftUI-Makros).
- Build-Guard: bricht ab, wenn `dist/Phonon.app` läuft — die App läuft produktiv aus `dist/`.
- JIT-/Library-Validation-Entitlements sind Pflicht (native Bibliothek aus dem venv).

## Gotchas

- App **nicht aus der Sandbox/headless starten** (Port 10210, Geister-Instanz) — der Nutzer startet sie selbst.
- Kein Auth im Wyoming-Protokoll → Bind `0.0.0.0` nur bewusst.
- Home Assistant: Wiedergabe auf HomePods läuft über pyatv/miniaudio. Von HA gelieferte
  Streaming-WAV hat einen Kopf mit Datenlänge 0 (kann stumm bleiben), HA-MP3 aus manchen Texten
  scheitert mit `DecodeError`. Bei Ansageproblemen die Ausgabe prüfen, nicht nur den HTTP-Status.

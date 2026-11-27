# Phonon (macOS Menüleisten-App)

Eine native macOS-**Menüleisten-App**, die einen lokalen **Sprachausgabe-Dienst mit
[Phonon](https://github.com/gradium-ai/xn-ptts)** (Gradium, On-Device-TTS) über das
**Wyoming-Protokoll** betreibt — **ohne Docker, ohne VM, ohne Cloud**. Gedacht als
Text-to-Speech für Home Assistant (z. B. Ansagen auf einem HomePod).

Stack: Swift · SwiftUI `MenuBarExtra` · gebündeltes CPython 3.14
([python-build-standalone](https://github.com/astral-sh/python-build-standalone))
· `ptts` + `wyoming` aus PyPI · `SMAppService`.

- **Monochromes Menüleisten-Symbol**, zeigt Status und Modell-Download.
- **Starten / Stoppen / Neu starten** mit Auto-Restart bei Absturz (Keepalive, exponentielles Backoff) und Mitteilung bei Absturz/Erholung.
- **Stimmenwahl** im Menü: die deutschen Stimmen des Phonon-Katalogs; Wechsel startet den Dienst neu.
- **Sprechtempo** einstellbar (Regler in den Einstellungen).
- **Protokoll** als Live-Fenster und als Datei.
- **Beim Anmelden starten** über `SMAppService` (wird beim ersten Start einmalig eingetragen), Dienst startet mit der App.
- **ptts/wyoming aktualisieren** per Knopfdruck (Versionsvergleich gegen PyPI, pip-Upgrade).
- Übernimmt eine verwaiste eigene Instanz, die nach einem App-Absturz noch den Port belegt.
- Läuft nach dem ersten Download **offline und ohne Token**: der Dienst startet das Modell von einer festen Revision aus dem lokalen Cache.

## Speicherort

Alles, was die App schreibt, liegt in **einem** Ordner:

```
~/Library/Phonon/venv/     Python-Umgebung mit ptts + wyoming (beim ersten Start angelegt)
~/Library/Phonon/models/   Hugging-Face-Cache mit dem Phonon-Modell (HF_HOME)
~/Library/Phonon/logs/     phonon.log
```

Die Einstellungen liegen wie bei jeder macOS-App in den Standard-Preferences
(`com.nicx.phonon-server`).

## Modell, Lizenz und Hugging-Face-Zugang

Das deutsche Modell [`gradium/phonon-40m-de`](https://huggingface.co/gradium/phonon-40m-de)
steht unter **CC BY-NC 4.0** (nur nicht kommerzielle Nutzung) und ist auf Hugging Face
**zugangsbeschränkt**: Vor dem ersten Download müssen die Bedingungen auf der Modellseite
akzeptiert werden (die Freigabe ist automatisch). Außerdem braucht die App **einmalig**
ein Hugging-Face-Zugriffstoken mit Leserechten.

1. Auf huggingface.co einloggen, die Bedingungen der Modellseite akzeptieren.
2. Unter *Settings → Access Tokens* ein Token vom Typ **Read** anlegen.
3. Das Token in `~/.cache/huggingface/token` ablegen (dort legt es auch `hf auth login` ab), ohne es in
   die Shell-Historie zu schreiben:

```bash
read -s "t?HF-Token: " && mkdir -p ~/.cache/huggingface && printf %s "$t" > ~/.cache/huggingface/token && chmod 600 ~/.cache/huggingface/token && unset t && echo " gespeichert"
```

Die App liest das Token nur für den Download (oder aus der Umgebungsvariable `HF_TOKEN`),
reicht es ausschließlich an den Download-Prozess weiter und speichert es nirgends. Danach
startet der Dienst ohne Token und ohne Netz.

## Home Assistant anbinden

1. **Einstellungen → Geräte & Dienste → Integration hinzufügen → Wyoming Protocol**
2. Host `127.0.0.1` (HA auf demselben Mac) bzw. die IP des Macs, Port `10210`.
3. Die neue TTS-Entity in `tts.speak` verwenden. Die Stimme lässt sich pro Aufruf wählen:

```yaml
action: tts.speak
target:
  entity_id: tts.phonon
data:
  media_player_entity_id: media_player.<dein_player>
  message: "Die Waschmaschine ist fertig."
  options:
    voice: Nele
```

**Für HomePods/AirPlay immer `preferred_format: wav` setzen**: Home Assistants
Wiedergabe über pyatv kann Dateien über 56 KiB sonst nicht dekodieren (bei MP3 etwa ab 6 Sekunden
Sprache, `HTTP 500`/`DecodeError`).

```yaml
  options:
    voice: Nele
    preferred_format: wav
```

Läuft Home Assistant auf einem anderen Rechner, in den Einstellungen „Erreichbar für: Alle
Geräte im Netz“ wählen — der Dienst hat **keine Authentifizierung**.

## Bauen

```bash
./Scripts/bundle-runtime.sh                                  # CPython 3.14 → ./Runtime (einmalig)
CODESIGN_IDENTITY="<deine Identität>" ./Scripts/make-app.sh  # dist/Phonon.app, signiert
open dist/Phonon.app
```

`make-app.sh` bricht ab, wenn die App gerade aus `dist/` läuft (der Build würde das laufende
Bundle löschen). Ohne `CODESIGN_IDENTITY` wird ad-hoc signiert; dann vergisst macOS
Berechtigungen (Mitteilungen, Anmeldeobjekt) bei jedem Rebuild.

## Aufbau

- `Sources/Phonon/` — die Menüleisten-App (Swift).
- `Server/phonon_wyoming.py` — der Wyoming-Server, ein kleines Python-Skript um das
  `ptts`-Paket. Es kann auch ohne die App laufen:
  `python Server/phonon_wyoming.py --model hf://gradium/phonon-40m-de --lang de`.

## Lizenz

Der Code dieses Repos steht unter MIT, siehe [LICENSE](LICENSE). Zur Laufzeit per pip
installiert und **nicht** Teil dieses Repos: `ptts` (MIT oder Apache-2.0) und `wyoming` (MIT).
Das Sprachmodell und die Stimmen werden von Gradium bereitgestellt und haben eigene Bedingungen
(Phonon 40m: CC BY-NC 4.0).

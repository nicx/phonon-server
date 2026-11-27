import Foundation

/// A German voice of the Phonon voice catalog (gradium/phonon-voices).
/// Small files, fetched by the server on first use — no download step in the app.
struct Voice: Identifiable, Hashable {
    let id: String          // name passed to the server ("default" = model voice)
    let note: String        // pitch class, measured on the voices' output (not guessed from names)
}

enum VoiceCatalog {
    /// Pitch classes come from measuring the median fundamental frequency of
    /// each voice speaking the same sentence on 2026-11-27: ≥195 Hz "höher",
    /// ≤146 Hz "tiefer"; Mirko (163 Hz) lies in between.
    static let german: [Voice] = [
        Voice(id: "default", note: "Modellstimme, tiefer"),
        Voice(id: "Nele", note: "höher"),
        Voice(id: "Josefine", note: "höher"),
        Voice(id: "Annika", note: "höher"),
        Voice(id: "Jette", note: "höher"),
        Voice(id: "Jule", note: "höher"),
        Voice(id: "Lotta", note: "höher"),
        Voice(id: "Svea", note: "höher"),
        Voice(id: "Mirko", note: "mittel"),
        Voice(id: "Mika", note: "tiefer"),
        Voice(id: "Leon", note: "tiefer"),
        Voice(id: "Anton", note: "tiefer"),
        Voice(id: "Mats", note: "tiefer"),
        Voice(id: "Henrik", note: "tiefer"),
    ]

    static func displayName(_ id: String) -> String { id == "default" ? "Standardstimme" : id }
}

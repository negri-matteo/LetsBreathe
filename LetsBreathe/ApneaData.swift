import Foundation
import SwiftUI
import Combine
import UniformTypeIdentifiers

// MARK: - Modello dello storico apnee

/// Una singola rilevazione (battito in bpm oppure ossigenazione in %).
struct VitalSample: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var value: Double
}

/// Un tentativo di apnea all'interno di una sessione.
struct ApneaAttempt: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var duration: Double          // secondi
    var beatPrevious: Bool        // ha superato il tentativo precedente della stessa sessione
    /// Recupero prima di questo tentativo, in secondi: nil per il primo della sessione.
    /// Il riposo dopo l'ultimo tentativo non viene registrato.
    /// Opzionale: le sessioni salvate prima non lo hanno e si leggono lo stesso.
    var restBefore: Double? = nil
}

struct ApneaSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date
    var attempts: [ApneaAttempt]
    var heartRate: [VitalSample] = []
    var oxygen: [VitalSample] = []
    /// Etichette scelte dall'utente per organizzare lo storico.
    var tags: [String] = []
    /// Nota libera scritta dall'utente.
    var note: String = ""

    enum CodingKeys: String, CodingKey {
        case id, start, end, attempts, heartRate, oxygen, tags, note
    }
}

extension ApneaSession {
    /// Decodifica tollerante: le sessioni salvate dalla versione 1.0 non hanno i tag.
    /// Sta in un'estensione, così resta disponibile l'inizializzatore con tutti i campi.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        attempts = try c.decode([ApneaAttempt].self, forKey: .attempts)
        heartRate = try c.decodeIfPresent([VitalSample].self, forKey: .heartRate) ?? []
        oxygen = try c.decodeIfPresent([VitalSample].self, forKey: .oxygen) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

// MARK: - Sessioni di respirazione

/// Una sessione fatta nella scheda Respira, completata o interrotta.
struct BreathingSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date
    var timerName: String
    /// Secondi di inspira, trattieni, espira, trattieni.
    var pattern: [Int]
    var plannedCycles: Int
    var completedCycles: Int
    /// Secondi di respirazione effettiva, senza conto alla rovescia e pause.
    var duration: Double
    var completed: Bool
    var heartRate: [VitalSample] = []
    var tags: [String] = []
    /// Nota libera scritta dall'utente.
    var note: String = ""

    enum CodingKeys: String, CodingKey {
        case id, start, end, timerName, pattern, plannedCycles, completedCycles, duration, completed, heartRate, tags, note
    }
}

extension BreathingSession {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        timerName = try c.decode(String.self, forKey: .timerName)
        pattern = try c.decode([Int].self, forKey: .pattern)
        plannedCycles = try c.decode(Int.self, forKey: .plannedCycles)
        completedCycles = try c.decode(Int.self, forKey: .completedCycles)
        duration = try c.decode(Double.self, forKey: .duration)
        completed = try c.decode(Bool.self, forKey: .completed)
        heartRate = try c.decodeIfPresent([VitalSample].self, forKey: .heartRate) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    /// "4-4-4-4"
    var patternString: String { pattern.map(String.init).joined(separator: "-") }

    var heartStats: (min: Double, avg: Double, max: Double)? {
        let values = heartRate.map(\.value)
        guard let low = values.min(), let high = values.max() else { return nil }
        return (low, values.reduce(0, +) / Double(values.count), high)
    }

    var averageHeartRate: Double? { heartStats?.avg }

    /// Differenza tra il battito medio dell'ultimo minuto e quello del primo.
    /// Negativa quando la respirazione ha rallentato il cuore. Serve almeno un minuto e mezzo di dati.
    var heartRateChange: Double? {
        guard let first = heartRate.first?.date, let last = heartRate.last?.date,
              last.timeIntervalSince(first) >= 90 else { return nil }
        func average(_ samples: [VitalSample]) -> Double? {
            samples.isEmpty ? nil : samples.reduce(0) { $0 + $1.value } / Double(samples.count)
        }
        guard let opening = average(heartRate.filter { $0.date <= first.addingTimeInterval(60) }),
              let closing = average(heartRate.filter { $0.date >= last.addingTimeInterval(-60) }) else { return nil }
        return closing - opening
    }
}

// MARK: - Tag

enum Tags {
    static let maxLength = 30

    /// Toglie spazi in eccesso e doppioni (senza badare a maiuscole e minuscole).
    static func normalized(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in tags {
            let clean = String(tag.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(maxLength))
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    static func contains(_ tags: [String], _ tag: String) -> Bool {
        tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }
}

extension ApneaSession {
    var bestHold: Double { attempts.map(\.duration).max() ?? 0 }
    var totalHold: Double { attempts.reduce(0) { $0 + $1.duration } }
    /// Somma dei recuperi tra un tentativo e l'altro.
    var totalRest: Double { attempts.reduce(0) { $0 + ($1.restBefore ?? 0) } }

    var averageHeartRate: Double? {
        guard !heartRate.isEmpty else { return nil }
        return heartRate.reduce(0) { $0 + $1.value } / Double(heartRate.count)
    }

    /// Battito minimo, medio e massimo durante un tentativo.
    func heartStats(for attempt: ApneaAttempt) -> (min: Double, avg: Double, max: Double)? {
        let end = attempt.start.addingTimeInterval(attempt.duration)
        let values = heartRate.filter { $0.date >= attempt.start && $0.date <= end }.map(\.value)
        guard let low = values.min(), let high = values.max() else { return nil }
        return (low, values.reduce(0, +) / Double(values.count), high)
    }

    /// Ossigenazione minima durante il tentativo e nei due minuti successivi
    /// (la desaturazione si legge al polso con un po' di ritardo).
    func oxygenMin(for attempt: ApneaAttempt) -> Double? {
        let end = attempt.start.addingTimeInterval(attempt.duration + 120)
        return oxygen.filter { $0.date >= attempt.start && $0.date <= end }.map(\.value).min()
    }
}

extension Double {
    /// 83.47 -> "1:23.4"
    var stopwatchString: String {
        let tenths = Int((Swift.max(self, 0) * 10).rounded(.down))
        return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }
}

// MARK: - Archivio sul dispositivo

/// Lo storico vive in file JSON nella cartella Application Support dell'app: resta solo sul telefono.
/// Apnea e respirazione hanno un file ciascuno.
@MainActor
final class ApneaStore: ObservableObject {
    @Published private(set) var sessions: [ApneaSession] = []                  // dalla più recente
    @Published private(set) var breathingSessions: [BreathingSession] = []     // dalla più recente
    /// Colore scelto per ogni tag. Chiave: tag in minuscolo. I tag senza colore usano quello predefinito.
    @Published private(set) var tagColors: [String: TagColor] = [:]

    private static let tagColorsKey = "tagColors"

    private let fileURL: URL
    private let breathingURL: URL

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("apnea-sessions.json")
        breathingURL = folder.appendingPathComponent("breathing-sessions.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([ApneaSession].self, from: data) {
            sessions = decoded.sorted { $0.start > $1.start }
        }
        if let data = try? Data(contentsOf: breathingURL),
           let decoded = try? JSONDecoder().decode([BreathingSession].self, from: data) {
            breathingSessions = decoded.sorted { $0.start > $1.start }
        }
        if let raw = UserDefaults.standard.dictionary(forKey: Self.tagColorsKey) as? [String: String] {
            tagColors = raw.compactMapValues(TagColor.init(rawValue:))
        }
    }

    // MARK: Respirazione

    func breathingSession(id: UUID) -> BreathingSession? {
        breathingSessions.first { $0.id == id }
    }

    func addBreathing(_ session: BreathingSession) {
        breathingSessions.insert(session, at: 0)
        saveBreathing()
    }

    func deleteBreathing(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        breathingSessions.removeAll { ids.contains($0.id) }
        saveBreathing()
    }

    // MARK: Tag (valgono per entrambi i tipi di sessione)

    /// Tutti i tag usati, in ordine alfabetico.
    var allTags: [String] {
        let tags = sessions.flatMap(\.tags) + breathingSessions.flatMap(\.tags)
        return Tags.normalized(tags).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Sostituisce i tag di una sessione, di apnea o di respirazione.
    func setTags(_ tags: [String], for id: UUID) {
        let clean = Tags.normalized(tags)
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            sessions[index].tags = clean
            save()
        } else if let index = breathingSessions.firstIndex(where: { $0.id == id }) {
            breathingSessions[index].tags = clean
            saveBreathing()
        }
    }

    /// Sostituisce la nota di una sessione, di apnea o di respirazione.
    func setNote(_ note: String, for id: UUID) {
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            guard sessions[index].note != clean else { return }
            sessions[index].note = clean
            save()
        } else if let index = breathingSessions.firstIndex(where: { $0.id == id }) {
            guard breathingSessions[index].note != clean else { return }
            breathingSessions[index].note = clean
            saveBreathing()
        }
    }

    /// Aggiunge i tag a più sessioni, lasciando quelli che hanno già.
    func addTags(_ tags: [String], to ids: Set<UUID>) {
        guard !tags.isEmpty, !ids.isEmpty else { return }
        for index in sessions.indices where ids.contains(sessions[index].id) {
            sessions[index].tags = Tags.normalized(sessions[index].tags + tags)
        }
        for index in breathingSessions.indices where ids.contains(breathingSessions[index].id) {
            breathingSessions[index].tags = Tags.normalized(breathingSessions[index].tags + tags)
        }
        save()
        saveBreathing()
    }

    /// Toglie un tag da tutte le sessioni.
    func removeTagEverywhere(_ tag: String) {
        func strip(_ tags: [String]) -> [String] {
            tags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
        }
        for index in sessions.indices { sessions[index].tags = strip(sessions[index].tags) }
        for index in breathingSessions.indices { breathingSessions[index].tags = strip(breathingSessions[index].tags) }
        tagColors[tag.lowercased()] = nil
        save()
        saveBreathing()
        saveTagColors()
    }

    /// Rinomina un tag in tutte le sessioni. Se il nuovo nome esiste già, i due tag diventano uno.
    func renameTag(_ old: String, to new: String) {
        guard let name = Tags.normalized([new]).first, name != old else { return }
        func rename(_ tags: [String]) -> [String] {
            Tags.normalized(tags.map { $0.caseInsensitiveCompare(old) == .orderedSame ? name : $0 })
        }
        for index in sessions.indices { sessions[index].tags = rename(sessions[index].tags) }
        for index in breathingSessions.indices { breathingSessions[index].tags = rename(breathingSessions[index].tags) }
        // Il colore segue il tag, a meno che il nome nuovo non ne abbia già uno.
        if let color = tagColors.removeValue(forKey: old.lowercased()), tagColors[name.lowercased()] == nil {
            tagColors[name.lowercased()] = color
        }
        save()
        saveBreathing()
        saveTagColors()
    }

    func color(for tag: String) -> TagColor {
        tagColors[tag.lowercased()] ?? .mint
    }

    func setColor(_ color: TagColor, for tag: String) {
        tagColors[tag.lowercased()] = color == .mint ? nil : color
        saveTagColors()
    }

    /// Quante sessioni (apnea e respirazione) hanno il tag.
    func sessionCount(for tag: String) -> Int {
        sessions.filter { Tags.contains($0.tags, tag) }.count
            + breathingSessions.filter { Tags.contains($0.tags, tag) }.count
    }

    private func saveTagColors() {
        UserDefaults.standard.set(tagColors.mapValues(\.rawValue), forKey: Self.tagColorsKey)
    }

    // MARK: Apnea

    var record: Double? { sessions.map(\.bestHold).max() }

    func session(id: UUID) -> ApneaSession? {
        sessions.first { $0.id == id }
    }

    func add(_ session: ApneaSession) {
        sessions.insert(session, at: 0)
        save()
    }

    func setOxygen(_ samples: [VitalSample], for id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].oxygen = samples
        save()
    }

    func delete(id: UUID) {
        delete(ids: [id])
    }

    func delete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        sessions.removeAll { ids.contains($0.id) }
        save()
    }

    /// Cancella tutto lo storico: apnea e respirazione.
    func deleteAll() {
        sessions.removeAll()
        breathingSessions.removeAll()
        tagColors.removeAll()
        save()
        saveBreathing()
        saveTagColors()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func saveBreathing() {
        guard let data = try? JSONEncoder().encode(breathingSessions) else { return }
        try? data.write(to: breathingURL, options: .atomic)
    }
}

// MARK: - Esportazione CSV

/// Cosa esportare: testo del file, nome e testi dell'email.
struct CSVPayload {
    var text: String
    var fileName: String
    var mailSubject: String
    var mailBody: String
}

enum CSVExporter {
    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    /// Il separatore segue le impostazioni del telefono: con la virgola decimale (Italia)
    /// i campi sono separati da punto e virgola, così Excel e Numbers aprono il file correttamente.
    private struct Format {
        let decimal = Locale.current.decimalSeparator ?? "."
        var separator: String { decimal == "," ? ";" : "," }
        let stamp = CSVExporter.formatter("yyyy-MM-dd HH:mm:ss")

        func number(_ value: Double?, _ digits: Int) -> String {
            guard let value else { return "" }
            return String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: decimal)
        }

        /// I tag vanno in un solo campo, separati da " | ". Il campo è tra virgolette se serve.
        func tags(_ tags: [String]) -> String {
            field(tags.joined(separator: " | "))
        }

        func field(_ text: String) -> String {
            guard text.contains(separator) || text.contains("\"") || text.contains("\n") else { return text }
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }

        func line(_ fields: [String]) -> String { fields.joined(separator: separator) }
    }

    private static func fileStamp(_ date: Date) -> String {
        formatter("yyyy-MM-dd_HHmm").string(from: date)
    }

    // MARK: Apnea

    static func payload(for sessions: [ApneaSession]) -> CSVPayload {
        let name: String
        if sessions.count == 1, let session = sessions.first {
            name = "apnea_" + fileStamp(session.start)
        } else {
            name = L("apnea_storico_", "apnea_history_") + fileStamp(Date())
        }
        let body = sessions.count == 1
            ? L("In allegato i dati di una sessione di apnea in formato CSV.", "Attached is the data from one breath-hold session in CSV format.")
            : L("In allegato i dati di \(sessions.count) sessioni di apnea in formato CSV.", "Attached is the data from \(sessions.count) breath-hold sessions in CSV format.")
        return CSVPayload(text: csv(for: sessions), fileName: name,
                          mailSubject: L("Sessioni di apnea", "Breath-hold sessions"), mailBody: body)
    }

    /// Una riga per ogni tentativo e per ogni rilevazione di battito e ossigeno.
    static func csv(for sessions: [ApneaSession]) -> String {
        let f = Format()
        var lines = [f.line([
            L("sessione", "session"), L("tipo", "type"), L("numero", "number"), L("data_ora", "date_time"), L("valore", "value"), L("unita", "unit"),
            L("superato_precedente", "beat_previous"), L("recupero_prima_s", "rest_before_s"), L("fc_min", "hr_min"), L("fc_media", "hr_avg"), L("fc_max", "hr_max"), "spo2_min", "tag", L("nota", "note")
        ])]

        for session in sessions.sorted(by: { $0.start < $1.start }) {
            let label = f.stamp.string(from: session.start)
            let tags = f.tags(session.tags)
            let note = f.field(session.note)

            for (index, attempt) in session.attempts.enumerated() {
                let heart = session.heartStats(for: attempt)
                lines.append(f.line([
                    label, L("apnea", "breath_hold"), "\(index + 1)", f.stamp.string(from: attempt.start),
                    f.number(attempt.duration, 1), "s", attempt.beatPrevious ? L("si", "yes") : "no",
                    f.number(attempt.restBefore, 1),
                    f.number(heart?.min, 0), f.number(heart?.avg, 0), f.number(heart?.max, 0),
                    f.number(session.oxygenMin(for: attempt), 0), tags, note
                ]))
            }
            for (index, sample) in session.heartRate.enumerated() {
                lines.append(f.line([
                    label, L("battito", "heart_rate"), "\(index + 1)", f.stamp.string(from: sample.date),
                    f.number(sample.value, 0), "bpm", "", "", "", "", "", "", tags, note
                ]))
            }
            for (index, sample) in session.oxygen.enumerated() {
                lines.append(f.line([
                    label, L("ossigeno", "oxygen"), "\(index + 1)", f.stamp.string(from: sample.date),
                    f.number(sample.value, 0), "%", "", "", "", "", "", "", tags, note
                ]))
            }
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: Respirazione

    static func payload(for sessions: [BreathingSession]) -> CSVPayload {
        let name: String
        if sessions.count == 1, let session = sessions.first {
            name = L("respirazione_", "breathing_") + fileStamp(session.start)
        } else {
            name = L("respirazione_storico_", "breathing_history_") + fileStamp(Date())
        }
        let body = sessions.count == 1
            ? L("In allegato i dati di una sessione di respirazione in formato CSV.", "Attached is the data from one breathing session in CSV format.")
            : L("In allegato i dati di \(sessions.count) sessioni di respirazione in formato CSV.", "Attached is the data from \(sessions.count) breathing sessions in CSV format.")
        return CSVPayload(text: csv(for: sessions), fileName: name,
                          mailSubject: L("Sessioni di respirazione", "Breathing sessions"), mailBody: body)
    }

    /// Una riga di riepilogo per ogni sessione, poi una per ogni rilevazione del battito.
    static func csv(for sessions: [BreathingSession]) -> String {
        let f = Format()
        var lines = [f.line([
            L("sessione", "session"), L("tipo", "type"), L("numero", "number"), L("data_ora", "date_time"), L("valore", "value"), L("unita", "unit"),
            "timer", L("schema_s", "pattern_s"), L("cicli_fatti", "cycles_done"), L("cicli_previsti", "cycles_planned"), L("completata", "completed"),
            L("fc_min", "hr_min"), L("fc_media", "hr_avg"), L("fc_max", "hr_max"), L("variazione_fc", "hr_change"), "tag", L("nota", "note")
        ])]

        for session in sessions.sorted(by: { $0.start < $1.start }) {
            let label = f.stamp.string(from: session.start)
            let tags = f.tags(session.tags)
            let note = f.field(session.note)
            let heart = session.heartStats
            lines.append(f.line([
                label, L("sessione", "session"), "1", label, f.number(session.duration, 0), "s",
                f.field(session.timerName), session.patternString, "\(session.completedCycles)", "\(session.plannedCycles)",
                session.completed ? L("si", "yes") : "no",
                f.number(heart?.min, 0), f.number(heart?.avg, 0), f.number(heart?.max, 0),
                f.number(session.heartRateChange, 0), tags, note
            ]))
            for (index, sample) in session.heartRate.enumerated() {
                lines.append(f.line([
                    label, L("battito", "heart_rate"), "\(index + 1)", f.stamp.string(from: sample.date),
                    f.number(sample.value, 0), "bpm", "", "", "", "", "", "", "", "", "", tags, note
                ]))
            }
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}

/// Documento usato da "Salva in File".
struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

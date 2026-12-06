import SwiftUI
import Charts

// Storico delle sessioni fatte nella scheda Respira: elenco e dettaglio.

// MARK: - Righe dell'elenco

struct BreathingRowHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text(L("Data", "Date")).frame(maxWidth: .infinity, alignment: .leading)
            Text("Timer").frame(width: 64, alignment: .leading)
            Text(L("Durata", "Time")).frame(width: 48, alignment: .trailing)
            Text(L("FC media", "Avg HR")).frame(width: 58, alignment: .trailing)
            // Spazio occupato dalla freccia delle righe sottostanti
            Color.clear.frame(width: 14, height: 1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

struct BreathingRow: View {
    let session: BreathingSession

    private var heartText: String {
        session.averageHeartRate.map { "\(Int($0.rounded()))" } ?? "-"
    }

    private var durationText: String { Int(session.duration.rounded()).clockString }

    var body: some View {
        HStack(spacing: 8) {
            Text(session.start.appFormatted(date: .abbreviated, time: .shortened))
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(session.timerName)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 64, alignment: .leading)
            Text(durationText)
                .foregroundStyle(session.completed ? Theme.mint : Color.white.opacity(0.7))
                .frame(width: 48, alignment: .trailing)
            Text(heartText)
                .frame(width: 58, alignment: .trailing)
        }
        .font(.system(.subheadline, design: .rounded))
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.start.appFormatted(date: .abbreviated, time: .shortened)), \(session.timerName), "
                            + (session.completed ? L("completata", "completed") : L("interrotta", "stopped"))
                            + ", \(durationText)")
    }
}

// MARK: - Dettaglio

struct BreathingDetailView: View {
    let sessionID: UUID

    @EnvironmentObject private var store: ApneaStore

    @State private var export = ExportState()
    @State private var tagEditor: TagEditorRequest?

    private var session: BreathingSession? { store.breathingSession(id: sessionID) }

    var body: some View {
        Group {
            if let session {
                content(session)
            } else {
                Text(L("Sessione non trovata", "Session not found"))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .navigationTitle(session?.start.appFormatted(date: .abbreviated, time: .shortened) ?? L("Sessione", "Session"))
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ExportMenu(payload: { CSVExporter.payload(for: session.map { [$0] } ?? []) }, state: $export)
                    .disabled(session == nil)
            }
        }
        .csvExport($export)
        .tagEditor($tagEditor)
    }

    private func whole(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))" } ?? "-"
    }

    private func offset(_ date: Date, in session: BreathingSession) -> Double {
        date.timeIntervalSince(session.start)
    }

    private func content(_ session: BreathingSession) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    StatTile(title: L("Durata", "Duration"), value: Int(session.duration.rounded()).clockString, tint: Theme.mint)
                    StatTile(title: L("Cicli", "Cycles"), value: "\(session.completedCycles)/\(session.plannedCycles)")
                    StatTile(title: L("FC media", "Avg HR"), value: whole(session.averageHeartRate), tint: Theme.azure)
                }

                TagCard(tags: session.tags) {
                    tagEditor = .single(session.id, tags: session.tags)
                }

                NoteCard(sessionID: session.id, note: session.note)

                DetailCard(title: "Timer") {
                    HStack(alignment: .firstTextBaseline) {
                        Text(session.timerName)
                            .font(.system(.title3, design: .rounded, weight: .bold))
                        Spacer()
                        Label(session.completed ? L("Completata", "Completed") : L("Interrotta", "Stopped"),
                              systemImage: session.completed ? "checkmark.seal.fill" : "stop.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(session.completed ? Theme.mint : Color.white.opacity(0.7))
                    }
                    HStack(spacing: 8) {
                        ForEach(Array(zip(BreathingAction.allCases, session.pattern)), id: \.0) { action, seconds in
                            VStack(spacing: 2) {
                                Text("\(seconds)s")
                                    .font(.system(.headline, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(seconds > 0 ? action.color : Color.white.opacity(0.35))
                                Text(action.shortTitle)
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    Text(L("Iniziata alle \(session.start.appFormatted(date: .omitted, time: .shortened)), finita alle \(session.end.appFormatted(date: .omitted, time: .shortened)). La durata non conta pause e conto alla rovescia.",
                           "Started at \(session.start.appFormatted(date: .omitted, time: .shortened)), ended at \(session.end.appFormatted(date: .omitted, time: .shortened)). Duration excludes pauses and the countdown."))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }

                heartCard(session)
            }
            .padding()
        }
        .fadeAboveTabBar()
        .foregroundStyle(.white)
    }

    private func heartCard(_ session: BreathingSession) -> some View {
        DetailCard(title: L("Battito cardiaco", "Heart rate")) {
            if let stats = session.heartStats {
                Chart(session.heartRate) { sample in
                    LineMark(x: .value(LK("Tempo", "Time"), offset(sample.date, in: session)),
                             y: .value(LK("Battito", "Heart rate"), sample.value))
                        .foregroundStyle(Theme.azure)
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxisLabel(LK("secondi dall'inizio", "seconds from start"))
                .chartYAxisLabel("bpm")
                .frame(height: 200)

                HStack(spacing: 10) {
                    StatTile(title: L("Minimo", "Min"), value: whole(stats.min))
                    StatTile(title: L("Medio", "Avg"), value: whole(stats.avg), tint: Theme.azure)
                    StatTile(title: L("Massimo", "Max"), value: whole(stats.max))
                }

                if let change = session.heartRateChange {
                    let rounded = Int(change.rounded())
                    HStack(spacing: 10) {
                        Image(systemName: rounded < 0 ? "arrow.down.heart.fill" : (rounded > 0 ? "arrow.up.heart.fill" : "heart.fill"))
                            .font(.title3)
                            .foregroundStyle(rounded < 0 ? Theme.mint : Theme.azure)
                        Text(changeText(rounded))
                            .font(.subheadline)
                    }
                }
                Text(L("Valori in battiti al minuto, dall'Apple Watch.", "Values in beats per minute, from Apple Watch."))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                Text(L("Nessun battito registrato: l'Apple Watch non era collegato durante la sessione.", "No heart rate recorded: Apple Watch wasn't connected during the session."))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private func changeText(_ change: Int) -> String {
        switch change {
        case ..<0:
            return L("Nell'ultimo minuto il battito era \(-change) bpm più basso che nel primo.", "In the last minute your heart rate was \(-change) bpm lower than in the first.")
        case 1...:
            return L("Nell'ultimo minuto il battito era \(change) bpm più alto che nel primo.", "In the last minute your heart rate was \(change) bpm higher than in the first.")
        default:
            return L("Il battito è rimasto stabile tra il primo e l'ultimo minuto.", "Your heart rate stayed steady between the first and last minute.")
        }
    }
}

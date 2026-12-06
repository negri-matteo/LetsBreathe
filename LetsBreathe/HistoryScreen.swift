import SwiftUI
import Charts
import UniformTypeIdentifiers
#if canImport(MessageUI)
import MessageUI
#endif

// MARK: - Esportazione (Salva in File, email)

struct ExportState {
    var payload: CSVPayload?
    var document: CSVDocument?
    var showExporter = false
    var showMail = false
    var mailUnavailable = false
}

struct ExportMenu: View {
    /// Il CSV si prepara solo quando serve.
    let payload: () -> CSVPayload
    @Binding var state: ExportState

    var body: some View {
        Menu {
            Button {
                prepare()
                state.showExporter = true
            } label: {
                Label(L("Salva il CSV in File", "Save CSV to Files"), systemImage: "folder")
            }
            Button {
                prepare()
                if MailComposer.canSend {
                    state.showMail = true
                } else {
                    state.mailUnavailable = true
                }
            } label: {
                Label(L("Invia il CSV per email", "Email the CSV"), systemImage: "envelope")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel(L("Esporta in CSV", "Export as CSV"))
    }

    private func prepare() {
        let payload = payload()
        state.payload = payload
        state.document = CSVDocument(text: payload.text)
    }
}

private struct CSVExportModifier: ViewModifier {
    @Binding var state: ExportState

    func body(content: Content) -> some View {
        content
            .fileExporter(isPresented: $state.showExporter,
                          document: state.document,
                          contentType: .commaSeparatedText,
                          defaultFilename: state.payload?.fileName ?? "letsbreathe") { _ in }
            .sheet(isPresented: $state.showMail) {
                #if canImport(MessageUI)
                MailComposer(subject: state.payload?.mailSubject ?? "Let's Breathe",
                             body: state.payload?.mailBody ?? "",
                             attachment: Data((state.document?.text ?? "").utf8),
                             fileName: (state.payload?.fileName ?? "letsbreathe") + ".csv") {
                    state.showMail = false
                }
                .ignoresSafeArea()
                #else
                EmptyView()
                #endif
            }
            .alert(L("Email non configurata", "Email not set up"), isPresented: $state.mailUnavailable) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(L("Aggiungi un account nell'app Mail oppure salva il CSV in File e allegalo da lì.", "Add an account in the Mail app, or save the CSV to Files and attach it from there."))
            }
    }
}

extension View {
    func csvExport(_ state: Binding<ExportState>) -> some View {
        modifier(CSVExportModifier(state: state))
    }
}

#if canImport(MessageUI)
struct MailComposer: UIViewControllerRepresentable {
    static var canSend: Bool { MFMailComposeViewController.canSendMail() }

    let subject: String
    let body: String
    let attachment: Data
    let fileName: String
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)
        controller.addAttachmentData(attachment, mimeType: "text/csv", fileName: fileName)
        return controller
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult,
                                   error: Error?) {
            onFinish()
        }
    }
}
#else
enum MailComposer {
    static var canSend: Bool { false }
}
#endif

// MARK: - Storico

/// Destinazione di navigazione per il dettaglio di una sessione di respirazione.
struct BreathingRoute: Hashable {
    let id: UUID
}

struct HistoryScreen: View {
    enum Kind: Hashable { case apnea, breathing }

    @EnvironmentObject private var store: ApneaStore

    @AppStorage("historyKind") private var kindRaw = "apnea"
    @State private var tagFilter: String?
    @State private var export = ExportState()
    @State private var pendingDelete: UUID?
    @State private var isSelecting = false
    @State private var selection: Set<UUID> = []
    @State private var confirmBatchDelete = false
    @State private var tagEditor: TagEditorRequest?

    private var kind: Kind { kindRaw == "breathing" ? .breathing : .apnea }

    private var kindBinding: Binding<Kind> {
        Binding(get: { kind }, set: { kindRaw = $0 == .breathing ? "breathing" : "apnea" })
    }

    // MARK: Dati filtrati

    private func matches(_ tags: [String]) -> Bool {
        guard let tagFilter else { return true }
        return Tags.contains(tags, tagFilter)
    }

    private var apneaSessions: [ApneaSession] { store.sessions.filter { matches($0.tags) } }
    private var breathingSessions: [BreathingSession] { store.breathingSessions.filter { matches($0.tags) } }

    /// Sessioni del tipo scelto, senza filtro.
    private var hasAnySession: Bool {
        kind == .apnea ? !store.sessions.isEmpty : !store.breathingSessions.isEmpty
    }

    /// Tag usati dalle sessioni del tipo scelto.
    private var kindTags: [String] {
        let tags = kind == .apnea ? store.sessions.flatMap(\.tags) : store.breathingSessions.flatMap(\.tags)
        return Tags.normalized(tags).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var visibleIDs: [UUID] {
        kind == .apnea ? apneaSessions.map(\.id) : breathingSessions.map(\.id)
    }

    private var allSelected: Bool {
        !visibleIDs.isEmpty && Set(visibleIDs).isSubset(of: selection)
    }

    private var selectionLabel: String {
        switch selection.count {
        case 0: return L("Nessuna selezionata", "None selected")
        case 1: return L("1 selezionata", "1 selected")
        default: return L("\(selection.count) selezionate", "\(selection.count) selected")
        }
    }

    /// Si esporta ciò che si vede: con il filtro solo le sessioni con quel tag,
    /// in modalità selezione solo quelle selezionate.
    private func exportPayload() -> CSVPayload {
        switch kind {
        case .apnea:
            let sessions = isSelecting ? apneaSessions.filter { selection.contains($0.id) } : apneaSessions
            return CSVExporter.payload(for: sessions)
        case .breathing:
            let sessions = isSelecting ? breathingSessions.filter { selection.contains($0.id) } : breathingSessions
            return CSVExporter.payload(for: sessions)
        }
    }

    private var exportDisabled: Bool {
        isSelecting ? selection.isEmpty : visibleIDs.isEmpty
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            List {
                controlsSection
                if !hasAnySession {
                    emptyState
                } else if visibleIDs.isEmpty {
                    noMatchState
                } else if kind == .apnea {
                    if !isSelecting {
                        apneaSummary
                        apneaChart
                    }
                    apneaList
                } else {
                    if !isSelecting {
                        breathingSummary
                        breathingCharts
                    }
                    breathingList
                }
            }
            .scrollContentBackground(.hidden)
            .fadeAboveTabBar()
            .background(AppBackground())
            .navigationTitle(L("Storico", "History"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !visibleIDs.isEmpty || isSelecting {
                        Button(isSelecting ? L("Fine", "Done") : L("Seleziona", "Select"), action: toggleSelectionMode)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    ExportMenu(payload: exportPayload, state: $export)
                        .disabled(exportDisabled)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting { selectionBar }
            }
            .navigationDestination(for: UUID.self) { id in
                SessionDetailView(sessionID: id)
            }
            .navigationDestination(for: BreathingRoute.self) { route in
                BreathingDetailView(sessionID: route.id)
            }
            .csvExport($export)
            .tagEditor($tagEditor)
            .onChange(of: kindRaw) { _, _ in
                tagFilter = nil
                selection.removeAll()
                isSelecting = false
            }
            .onChange(of: kindTags) { _, tags in
                // Il tag del filtro è stato tolto da tutte le sessioni.
                if let tagFilter, !Tags.contains(tags, tagFilter) { self.tagFilter = nil }
            }
            .confirmationDialog(
                L("Eliminare questa sessione?", "Delete this session?"),
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { id in
                Button(L("Elimina", "Delete"), role: .destructive) { delete([id]) }
                Button(L("Annulla", "Cancel"), role: .cancel) {}
            } message: { _ in
                Text(L("I dati della sessione vengono rimossi dal telefono e l'azione non si può annullare.", "The session data will be removed from this phone. This can't be undone."))
            }
            .confirmationDialog(
                selection.count == 1 ? L("Eliminare la sessione selezionata?", "Delete the selected session?")
                                     : L("Eliminare \(selection.count) sessioni?", "Delete \(selection.count) sessions?"),
                isPresented: $confirmBatchDelete,
                titleVisibility: .visible
            ) {
                Button(L("Elimina", "Delete"), role: .destructive, action: deleteSelected)
                Button(L("Annulla", "Cancel"), role: .cancel) {}
            } message: {
                Text(L("I dati vengono rimossi dal telefono e l'azione non si può annullare.", "The data will be removed from this phone. This can't be undone."))
            }
        }
        .tint(Theme.mint)
        .preferredColorScheme(.dark)
    }

    // MARK: Controlli in cima

    private var controlsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Picker(L("Tipo di sessione", "Session type"), selection: kindBinding) {
                    Text("Apnea").tag(Kind.apnea)
                    Text(L("Respirazione", "Breathing")).tag(Kind.breathing)
                }
                .pickerStyle(.segmented)
                .disabled(isSelecting)

                if !kindTags.isEmpty {
                    TagFilterBar(tags: kindTags, selection: $tagFilter)
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private var emptyState: some View {
        Section {
            VStack(spacing: 14) {
                Image(systemName: kind == .apnea ? "stopwatch" : "wind")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.accentGradient)
                Text(L("Ancora nessuna sessione", "No sessions yet"))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Text(kind == .apnea
                     ? L("Fai una sessione nella scheda Apnea: tempi, battito e ossigenazione compaiono qui.", "Do a session in the Apnea tab: times, heart rate and blood oxygen will appear here.")
                     : L("Fai una sessione nella scheda Respira: durata e battito compaiono qui. Si salvano anche quelle interrotte, se durano almeno 20 secondi.", "Do a session in the Breathe tab: duration and heart rate will appear here. Stopped sessions are saved too, if they last at least 20 seconds."))
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .listRowBackground(Color.clear)
        }
    }

    private var noMatchState: some View {
        Section {
            VStack(spacing: 10) {
                Text(L("Nessuna sessione con questo tag", "No sessions with this tag"))
                    .font(.system(.headline, design: .rounded))
                Button(L("Mostra tutte", "Show all")) { tagFilter = nil }
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Apnea

    private var apneaSummary: some View {
        let sessions = apneaSessions
        return Section {
            HStack(spacing: 10) {
                StatTile(title: L("Sessioni", "Sessions"), value: "\(sessions.count)")
                StatTile(title: "Record", value: (sessions.map(\.bestHold).max() ?? 0).stopwatchString, tint: Theme.mint)
                StatTile(title: L("Apnea totale", "Total apnea"), value: Int(sessions.reduce(0) { $0 + $1.totalHold }).clockString, tint: Theme.cyan)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private var apneaChart: some View {
        let sessions = apneaSessions
        return Section(L("Miglior tempo per sessione", "Best time per session")) {
            if sessions.count > 1 {
                Chart(Array(sessions.reversed())) { session in
                    LineMark(x: .value(LK("Data", "Date"), session.start),
                             y: .value(LK("Secondi", "Seconds"), session.bestHold))
                        .foregroundStyle(Theme.mint)
                        .interpolationMethod(.monotone)
                    PointMark(x: .value(LK("Data", "Date"), session.start),
                              y: .value(LK("Secondi", "Seconds"), session.bestHold))
                        .foregroundStyle(Theme.mint)
                }
                .chartYAxisLabel(LK("secondi", "seconds"))
                .dayAxis(for: sessions.map(\.start))
                .frame(height: 180)
                .padding(.vertical, 6)
            } else {
                Text(L("Il grafico dell'andamento compare dalla seconda sessione.", "The progress chart appears from your second session."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Theme.card)
    }

    private var apneaList: some View {
        Section {
            if !isSelecting { SessionRowHeader() }
            ForEach(apneaSessions) { session in
                row(id: session.id, tags: session.tags, hasNote: !session.note.isEmpty, value: session.id) {
                    SessionRow(session: session)
                }
            }
        } header: {
            Text(L("Sessioni", "Sessions"))
        } footer: {
            listFooter
        }
        .listRowBackground(Theme.card)
    }

    // MARK: Respirazione

    private var breathingSummary: some View {
        let sessions = breathingSessions
        let total = sessions.reduce(0) { $0 + $1.duration }
        let averages = sessions.compactMap(\.averageHeartRate)
        let heart = averages.isEmpty ? "-" : "\(Int((averages.reduce(0, +) / Double(averages.count)).rounded()))"
        return Section {
            HStack(spacing: 10) {
                StatTile(title: L("Sessioni", "Sessions"), value: "\(sessions.count)")
                StatTile(title: L("Tempo totale", "Total time"), value: Int(total.rounded()).clockString, tint: Theme.mint)
                StatTile(title: L("FC media", "Avg HR"), value: heart, tint: Theme.azure)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private var breathingCharts: some View {
        let sessions = Array(breathingSessions.reversed())
        let withHeart = sessions.filter { $0.averageHeartRate != nil }
        return Group {
            Section(L("Minuti al giorno", "Minutes per day")) {
                if sessions.count > 1 {
                    Chart(sessions) { session in
                        BarMark(x: .value(LK("Data", "Date"), session.start, unit: .day),
                                y: .value(LK("Minuti", "Minutes"), session.duration / 60))
                            .foregroundStyle(Theme.accentGradient)
                            .cornerRadius(4)
                    }
                    .chartYAxisLabel(LK("minuti", "minutes"))
                    .dayAxis(for: sessions.map(\.start))
                    .frame(height: 160)
                    .padding(.vertical, 6)
                } else {
                    Text(L("Il grafico compare dalla seconda sessione.", "The chart appears from your second session."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if withHeart.count > 1 {
                Section(L("Battito medio per sessione", "Average heart rate per session")) {
                    Chart(withHeart) { session in
                        LineMark(x: .value(LK("Data", "Date"), session.start),
                                 y: .value(LK("Battito", "Heart rate"), session.averageHeartRate ?? 0))
                            .foregroundStyle(Theme.azure)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value(LK("Data", "Date"), session.start),
                                  y: .value(LK("Battito", "Heart rate"), session.averageHeartRate ?? 0))
                            .foregroundStyle(Theme.azure)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxisLabel("bpm")
                    .dayAxis(for: withHeart.map(\.start))
                    .frame(height: 160)
                    .padding(.vertical, 6)
                }
            }
        }
        .listRowBackground(Theme.card)
    }

    private var breathingList: some View {
        Section {
            if !isSelecting { BreathingRowHeader() }
            ForEach(breathingSessions) { session in
                row(id: session.id, tags: session.tags, hasNote: !session.note.isEmpty, value: BreathingRoute(id: session.id)) {
                    BreathingRow(session: session)
                }
            }
        } header: {
            Text(L("Sessioni", "Sessions"))
        } footer: {
            listFooter
        }
        .listRowBackground(Theme.card)
    }

    // MARK: Righe

    private var listFooter: some View {
        Text(isSelecting
             ? L("Tocca le sessioni, poi usa i pulsanti in basso per aggiungere tag o eliminarle.", "Tap sessions, then use the buttons below to add tags or delete them.")
             : L("I dati restano solo su questo iPhone. Tocca una sessione per i dettagli. Scorri una riga verso destra per i tag, verso sinistra per eliminarla.", "Data stays on this iPhone only. Tap a session for details. Swipe a row right for tags, left to delete it."))
    }

    /// Riga dell'elenco: collegamento al dettaglio, oppure casella in modalità selezione.
    @ViewBuilder
    private func row<Route: Hashable, Content: View>(id: UUID, tags: [String], hasNote: Bool, value: Route,
                                                     @ViewBuilder content: () -> Content) -> some View {
        let label = VStack(alignment: .leading, spacing: 4) {
            content()
            TagLine(tags: tags, hasNote: hasNote)
        }
        if isSelecting {
            let isOn = selection.contains(id)
            Button {
                toggle(id)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isOn ? Theme.mint : Color.white.opacity(0.35))
                    label
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        } else {
            NavigationLink(value: value) { label }
                .swipeActions(edge: .leading) {
                    Button {
                        tagEditor = .single(id, tags: tags)
                    } label: {
                        Label("Tag", systemImage: "tag")
                    }
                    .tint(Theme.cobalt)
                }
                .swipeActions(edge: .trailing) {
                    Button {
                        pendingDelete = id
                    } label: {
                        Label(L("Elimina", "Delete"), systemImage: "trash")
                    }
                    .tint(.red)
                }
        }
    }

    /// Barra che compare in fondo durante la selezione.
    private var selectionBar: some View {
        HStack(spacing: 10) {
            Button(allSelected ? L("Deseleziona tutto", "Deselect all") : L("Seleziona tutto", "Select all")) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if allSelected {
                        selection.removeAll()
                    } else {
                        selection = Set(visibleIDs)
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.mint)

            Spacer(minLength: 8)

            Text(selectionLabel)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)

            Button {
                tagEditor = .batch(selection)
            } label: {
                Image(systemName: "tag")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selection.isEmpty ? Color.white.opacity(0.3) : Theme.mint)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(selection.isEmpty)
            .accessibilityLabel(L("Aggiungi tag alle sessioni selezionate", "Add tags to selected sessions"))

            Button {
                confirmBatchDelete = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selection.isEmpty ? Color.white.opacity(0.3) : Color.red)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(selection.isEmpty)
            .accessibilityLabel(L("Elimina le sessioni selezionate", "Delete selected sessions"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial)
        .overlay(Rectangle().fill(Theme.stroke).frame(height: 1), alignment: .top)
        .transition(.move(edge: .bottom))
    }

    // MARK: Azioni

    private func toggleSelectionMode() {
        withAnimation(.easeInOut(duration: 0.25)) {
            isSelecting.toggle()
            if !isSelecting { selection.removeAll() }
        }
    }

    private func toggle(_ id: UUID) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    private func delete(_ ids: Set<UUID>) {
        if kind == .apnea {
            store.delete(ids: ids)
        } else {
            store.deleteBreathing(ids: ids)
        }
    }

    private func deleteSelected() {
        withAnimation(.easeInOut(duration: 0.25)) {
            delete(selection)
            selection.removeAll()
            if visibleIDs.isEmpty { isSelecting = false }
        }
    }
}

// MARK: - Asse delle date

extension View {
    /// Etichette dell'asse X sempre come giorno e mese ("5 dic"), mai come ore.
    /// Con pochi giorni una tacca per giorno, altrimenti le sceglie il grafico.
    func dayAxis(for dates: [Date]) -> some View {
        let span = (dates.max() ?? .now).timeIntervalSince(dates.min() ?? .now)
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return chartXAxis {
            if span < 6 * 86_400 {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: format)
                }
            } else {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: format)
                }
            }
        }
    }
}

private struct SessionRowHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text(L("Data", "Date")).frame(maxWidth: .infinity, alignment: .leading)
            Text(L("Tent.", "Att.")).frame(width: 40, alignment: .trailing)
            Text(L("Migliore", "Best")).frame(width: 70, alignment: .trailing)
            Text(L("FC media", "Avg HR")).frame(width: 62, alignment: .trailing)
            // Spazio occupato dalla freccia delle righe sottostanti
            Color.clear.frame(width: 14, height: 1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}

private struct SessionRow: View {
    let session: ApneaSession

    private var heartText: String {
        session.averageHeartRate.map { "\(Int($0.rounded()))" } ?? "-"
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(session.start.appFormatted(date: .abbreviated, time: .shortened))
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(session.attempts.count)")
                .frame(width: 40, alignment: .trailing)
            Text(session.bestHold.stopwatchString)
                .foregroundStyle(Theme.mint)
                .frame(width: 70, alignment: .trailing)
            Text(heartText)
                .frame(width: 62, alignment: .trailing)
        }
        .font(.system(.subheadline, design: .rounded))
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.start.appFormatted(date: .abbreviated, time: .shortened)), "
                            + L("\(session.attempts.count) tentativi, migliore \(session.bestHold.stopwatchString)", "\(session.attempts.count) attempts, best \(session.bestHold.stopwatchString)"))
    }
}

// MARK: - Dettaglio sessione

struct SessionDetailView: View {
    let sessionID: UUID

    @EnvironmentObject private var store: ApneaStore
    @EnvironmentObject private var vitals: VitalsMonitor

    @State private var export = ExportState()
    @State private var refreshing = false
    @State private var tagEditor: TagEditorRequest?

    private var session: ApneaSession? { store.session(id: sessionID) }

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

    private func offset(_ date: Date, in session: ApneaSession) -> Double {
        date.timeIntervalSince(session.start)
    }

    private func whole(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))" } ?? "-"
    }

    private func content(_ session: ApneaSession) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    StatTile(title: L("Tentativi", "Attempts"), value: "\(session.attempts.count)")
                    StatTile(title: L("Migliore", "Best"), value: session.bestHold.stopwatchString, tint: Theme.mint)
                    StatTile(title: L("FC media", "Avg HR"), value: whole(session.averageHeartRate), tint: Theme.azure)
                }

                TagCard(tags: session.tags) {
                    tagEditor = .single(session.id, tags: session.tags)
                }

                NoteCard(sessionID: session.id, note: session.note)

                DetailCard(title: L("Tempi di apnea", "Breath-hold times")) {
                    Chart(Array(session.attempts.enumerated()), id: \.element.id) { index, attempt in
                        BarMark(x: .value(LK("Tentativo", "Attempt"), "\(index + 1)"),
                                y: .value(LK("Secondi", "Seconds"), attempt.duration))
                            .foregroundStyle(attempt.beatPrevious ? Theme.mint : Theme.azure)
                            .cornerRadius(5)
                    }
                    .chartYAxisLabel(LK("secondi", "seconds"))
                    .frame(height: 180)
                    Text(L("In verde i tentativi che hanno superato il precedente.", "Attempts that beat the previous one are shown in green."))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }

                DetailCard(title: L("Battito cardiaco", "Heart rate")) {
                    if session.heartRate.isEmpty {
                        Text(L("Nessun battito registrato: l'Apple Watch non era collegato durante la sessione.", "No heart rate recorded: Apple Watch wasn't connected during the session."))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        Chart {
                            ForEach(session.attempts) { attempt in
                                RectangleMark(
                                    xStart: .value(LK("Inizio", "Start"), offset(attempt.start, in: session)),
                                    xEnd: .value(LK("Fine", "End"), offset(attempt.start, in: session) + attempt.duration)
                                )
                                .foregroundStyle(Theme.mint.opacity(0.16))
                            }
                            ForEach(session.heartRate) { sample in
                                LineMark(x: .value(LK("Tempo", "Time"), offset(sample.date, in: session)),
                                         y: .value(LK("Battito", "Heart rate"), sample.value))
                                    .foregroundStyle(Theme.azure)
                                    .interpolationMethod(.monotone)
                            }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .chartXAxisLabel(LK("secondi dall'inizio", "seconds from start"))
                        .chartYAxisLabel("bpm")
                        .frame(height: 200)
                        Text(L("Le fasce verdi indicano i momenti di apnea.", "Green bands mark the breath-holds."))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }

                DetailCard(title: L("Ossigenazione", "Blood oxygen")) {
                    if session.oxygen.isEmpty {
                        Text(L("Nessuna lettura trovata in Salute per questa sessione. L'Apple Watch misura l'ossigeno in automatico solo ogni tanto: per avere il dato, durante il recupero avvia una misurazione dall'app Livelli O₂ dell'orologio, poi aggiorna.", "No readings found in Health for this session. Apple Watch measures blood oxygen automatically only now and then: to get a reading, start a measurement from the Blood Oxygen app on your watch during recovery, then refresh."))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        if session.oxygen.count > 1 {
                            Chart(session.oxygen) { sample in
                                PointMark(x: .value(LK("Tempo", "Time"), offset(sample.date, in: session)),
                                          y: .value("SpO₂", sample.value))
                                    .foregroundStyle(Theme.cyan)
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartXAxisLabel(LK("secondi dall'inizio", "seconds from start"))
                            .chartYAxisLabel(LK("percentuale", "percent"))
                            .frame(height: 140)
                        }
                        ForEach(session.oxygen) { sample in
                            HStack {
                                Text(sample.date.appFormatted(date: .omitted, time: .standard))
                                Spacer()
                                Text(verbatim: "\(Int(sample.value.rounded()))%")
                                    .foregroundStyle(Theme.cyan)
                            }
                            .font(.system(.subheadline, design: .rounded))
                            .monospacedDigit()
                        }
                    }
                    Button {
                        refreshOxygen(for: session)
                    } label: {
                        Label(refreshing ? L("Aggiornamento in corso", "Refreshing") : L("Aggiorna da Salute", "Refresh from Health"),
                              systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(refreshing)
                }

                DetailCard(title: L("Tabella dei tentativi", "Attempts table")) {
                    Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            Text(L("N.", "No."))
                            Text(L("Recup.", "Rest"))
                            Text(L("Durata", "Duration"))
                            Text(L("FC min", "Min HR"))
                            Text(L("FC med", "Avg HR"))
                            Text(L("FC max", "Max HR"))
                            Text("SpO₂")
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))

                        ForEach(Array(session.attempts.enumerated()), id: \.element.id) { index, attempt in
                            let heart = session.heartStats(for: attempt)
                            GridRow {
                                Text("\(index + 1)")
                                Text(attempt.restBefore.map { Int($0.rounded()).clockString } ?? "-")
                                    .foregroundStyle(Theme.cobalt)
                                Text(attempt.duration.stopwatchString)
                                    .foregroundStyle(attempt.beatPrevious ? Theme.mint : Color.white)
                                Text(whole(heart?.min))
                                Text(whole(heart?.avg))
                                Text(whole(heart?.max))
                                Text(whole(session.oxygenMin(for: attempt)))
                            }
                            .font(.system(.subheadline, design: .rounded))
                            .monospacedDigit()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Text(L("Recup.: riposo prima del tentativo. FC in battiti al minuto. SpO₂: valore minimo in percentuale, letto fino a due minuti dopo il tentativo.", "Rest: recovery before the attempt. HR in beats per minute. SpO₂: lowest value in percent, read up to two minutes after the attempt."))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding()
        }
        .fadeAboveTabBar()
        .foregroundStyle(.white)
    }

    private func refreshOxygen(for session: ApneaSession) {
        let id = session.id
        let from = session.start.addingTimeInterval(-300)
        let to = session.end.addingTimeInterval(300)
        refreshing = true
        Task {
            let oxygen = await vitals.oxygenSamples(from: from, to: to)
            if !oxygen.isEmpty { store.setOxygen(oxygen, for: id) }
            refreshing = false
        }
    }
}

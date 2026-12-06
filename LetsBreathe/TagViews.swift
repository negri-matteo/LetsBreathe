import SwiftUI

// Tag delle sessioni: etichette libere (es. "mattina", "gara", "dopo cena") per organizzare lo storico.
// Valgono per le sessioni di apnea e di respirazione.

// MARK: - Disposizione a capo

/// Mette le viste in fila e va a capo quando finisce lo spazio.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var items: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.items.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + spacing)
            }
            current.width = current.items.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.items.append(index)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - Colori

/// Colori a scelta per i tag. Il nome resta fisso nei dati salvati.
enum TagColor: String, CaseIterable, Identifiable {
    case mint, cyan, azure, violet, pink, coral, amber, lime

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .mint: return Theme.mint
        case .cyan: return Theme.cyan
        case .azure: return Theme.azure
        case .violet: return Color(hex: 0xA78BFA)
        case .pink: return Color(hex: 0xF472B6)
        case .coral: return Color(hex: 0xFB7185)
        case .amber: return Color(hex: 0xFBBF24)
        case .lime: return Color(hex: 0xA3E635)
        }
    }

    var name: String {
        switch self {
        case .mint: return L("Menta", "Mint")
        case .cyan: return L("Ciano", "Cyan")
        case .azure: return L("Azzurro", "Azure")
        case .violet: return L("Viola", "Violet")
        case .pink: return L("Rosa", "Pink")
        case .coral: return L("Corallo", "Coral")
        case .amber: return L("Ambra", "Amber")
        case .lime: return L("Lime", "Lime")
        }
    }
}

/// Riga di cerchi colorati per scegliere il colore di un tag.
struct TagColorPicker: View {
    @Binding var selection: TagColor
    var size: CGFloat = 40
    var columns = 4

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: size * 0.35) {
            ForEach(TagColor.allCases) { option in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { selection = option }
                } label: {
                    ZStack {
                        Circle()
                            .fill(option.color)
                            .frame(width: size, height: size)
                        if option == selection {
                            Image(systemName: "checkmark")
                                .font(.system(size: size * 0.4, weight: .bold))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                    .overlay(Circle().stroke(Color.white.opacity(option == selection ? 0.9 : 0), lineWidth: 2).padding(-3))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
    }
}

// MARK: - Visualizzazione

/// Un tag come piccola capsula, nel suo colore.
struct TagChip: View {
    let tag: String
    var color: Color = Theme.mint
    var selected = false

    var body: some View {
        Text(tag)
            .font(.system(.caption, design: .rounded, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(selected ? Theme.ink : color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(color.opacity(selected ? 1 : 0.14)))
            .overlay(Capsule().stroke(color.opacity(selected ? 0 : 0.35), lineWidth: 1))
    }
}

/// Riga compatta sotto le sessioni dell'elenco: un pallino colorato per ogni tag.
struct TagLine: View {
    let tags: [String]
    /// Mostra l'icona della nota quando la sessione ne ha una.
    var hasNote = false
    @EnvironmentObject private var store: ApneaStore

    var body: some View {
        if !tags.isEmpty || hasNote {
            HStack(spacing: 8) {
                if hasNote {
                    Image(systemName: "note.text")
                        .foregroundStyle(.white.opacity(0.6))
                }
                ForEach(tags, id: \.self) { tag in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(store.color(for: tag).color)
                            .frame(width: 7, height: 7)
                        Text(tag)
                            .foregroundStyle(store.color(for: tag).color.opacity(0.9))
                    }
                }
            }
            .lineLimit(1)
            .font(.system(.caption2, design: .rounded, weight: .medium))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((hasNote ? L("Con nota. ", "Has a note. ") : "")
                                + (tags.isEmpty ? "" : L("Tag: ", "Tags: ") + tags.joined(separator: ", ")))
        }
    }
}

/// Scheda "Tag" nel dettaglio di una sessione.
struct TagCard: View {
    let tags: [String]
    let onEdit: () -> Void
    @EnvironmentObject private var store: ApneaStore

    var body: some View {
        DetailCard(title: "Tag", trailing: {
            Button(tags.isEmpty ? L("Aggiungi", "Add") : L("Modifica", "Edit"), action: onEdit)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mint)
        }) {
            if tags.isEmpty {
                Text(L("Nessun tag. Aggiungine uno per ritrovare la sessione con il filtro dello storico.",
                       "No tags. Add one to find this session with the history filter."))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                FlowLayout {
                    ForEach(tags, id: \.self) { TagChip(tag: $0, color: store.color(for: $0).color) }
                }
            }
        }
    }
}

/// Filtro dello storico: "Tutti" più un tag alla volta.
struct TagFilterBar: View {
    let tags: [String]
    @Binding var selection: String?
    @EnvironmentObject private var store: ApneaStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(L("Tutti", "All"), color: Theme.mint, isOn: selection == nil) { selection = nil }
                ForEach(tags, id: \.self) { tag in
                    chip(tag, color: store.color(for: tag).color,
                         isOn: selection.map { $0.caseInsensitiveCompare(tag) == .orderedSame } ?? false) {
                        selection = tag
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        .accessibilityLabel(L("Filtra per tag", "Filter by tag"))
    }

    private func chip(_ title: String, color: Color, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2), action)
        } label: {
            TagChip(tag: title, color: color, selected: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Modifica di nome e colore

/// Rinomina un tag, ne cambia il colore o lo elimina da tutte le sessioni.
struct TagSettingsView: View {
    let tag: String
    /// Chiamata con il nome finale, dopo il salvataggio (o con nil se il tag è stato eliminato).
    var onFinish: (String?) -> Void = { _ in }

    @EnvironmentObject private var store: ApneaStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var color: TagColor = .mint

    init(tag: String, onFinish: @escaping (String?) -> Void = { _ in }) {
        self.tag = tag
        self.onFinish = onFinish
        _name = State(initialValue: tag)
    }

    private var cleanName: String { Tags.normalized([name]).first ?? "" }

    /// Il nuovo nome è già usato da un altro tag: i due verranno uniti.
    private var mergesInto: String? {
        let clean = cleanName
        guard !clean.isEmpty, clean.caseInsensitiveCompare(tag) != .orderedSame else { return nil }
        return store.allTags.first { $0.caseInsensitiveCompare(clean) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(L("Nome del tag", "Tag name"), text: $name)
                        .onChange(of: name) { _, value in
                            if value.count > Tags.maxLength { name = String(value.prefix(Tags.maxLength)) }
                        }
                } header: {
                    Text(L("Nome", "Name"))
                } footer: {
                    if let target = mergesInto {
                        Text(L("Esiste già il tag \"\(target)\": le sessioni dei due tag verranno unite.",
                               "The tag \"\(target)\" already exists: the sessions of both tags will be merged."))
                    } else {
                        Text(L("Il nome cambia in tutte le sessioni che hanno questo tag.",
                               "The name changes in every session with this tag."))
                    }
                }

                Section(L("Colore", "Color")) {
                    TagColorPicker(selection: $color)
                    .padding(.vertical, 8)

                    HStack {
                        Text(L("Anteprima", "Preview"))
                            .foregroundStyle(.white.opacity(0.7))
                        Spacer()
                        TagChip(tag: cleanName.isEmpty ? tag : cleanName, color: color.color)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        store.removeTagEverywhere(tag)
                        onFinish(nil)
                        dismiss()
                    } label: {
                        Label(L("Elimina il tag", "Delete tag"), systemImage: "trash")
                    }
                } footer: {
                    let count = store.sessionCount(for: tag)
                    Text(count == 1
                         ? L("Usato in 1 sessione. Eliminandolo la sessione resta, perde solo il tag.", "Used in 1 session. Deleting it keeps the session; it only loses the tag.")
                         : L("Usato in \(count) sessioni. Eliminandolo le sessioni restano, perdono solo il tag.", "Used in \(count) sessions. Deleting it keeps the sessions; they only lose the tag."))
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(L("Modifica tag", "Edit tag"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Annulla", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Salva", "Save"), action: save)
                        .fontWeight(.semibold)
                        .disabled(cleanName.isEmpty)
                }
            }
            .onAppear { color = store.color(for: tag) }
        }
        .tint(Theme.mint)
        .preferredColorScheme(.dark)
    }

    private func save() {
        let final = cleanName
        guard !final.isEmpty else { return }
        // Se il nome esiste già il tag si unisce a quello e ne prende il colore scelto qui.
        let target = mergesInto ?? final
        store.renameTag(tag, to: target)
        store.setColor(color, for: target)
        onFinish(target)
        dismiss()
    }
}

/// Elenco di tutti i tag, dalle Info: per rinominarli, cambiarne il colore o eliminarli.
struct TagManagerView: View {
    @EnvironmentObject private var store: ApneaStore
    @State private var editing: EditingTag?

    struct EditingTag: Identifiable {
        let tag: String
        var id: String { tag }
    }

    var body: some View {
        List {
            if store.allTags.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "tag")
                            .font(.system(size: 40))
                            .foregroundStyle(Theme.accentGradient)
                        Text(L("Ancora nessun tag", "No tags yet"))
                            .font(.system(.headline, design: .rounded))
                        Text(L("Aggiungi i tag alle sessioni dallo Storico: qui potrai rinominarli, cambiarne il colore o eliminarli.",
                               "Add tags to sessions from History: here you can rename them, change their color or delete them."))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(store.allTags, id: \.self) { tag in
                        Button {
                            editing = EditingTag(tag: tag)
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(store.color(for: tag).color)
                                    .frame(width: 14, height: 14)
                                Text(tag)
                                    .foregroundStyle(.white)
                                Spacer()
                                Text("\(store.sessionCount(for: tag))")
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.5))
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.3))
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("\(tag), " + L("\(store.sessionCount(for: tag)) sessioni", "\(store.sessionCount(for: tag)) sessions"))
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.removeTagEverywhere(tag)
                            } label: {
                                Label(L("Elimina", "Delete"), systemImage: "trash")
                            }
                            .tint(.red)
                        }
                    }
                } footer: {
                    Text(L("Il numero indica quante sessioni hanno il tag. Tocca un tag per rinominarlo o cambiarne il colore, scorri verso sinistra per eliminarlo.",
                           "The number shows how many sessions have the tag. Tap a tag to rename it or change its color, swipe left to delete it."))
                }
                .listRowBackground(Theme.card)
            }
        }
        .scrollContentBackground(.hidden)
        .fadeAboveTabBar()
        .background(AppBackground())
        .navigationTitle("Tag")
        .inlineNavigationTitle()
        .sheet(item: $editing) { item in
            TagSettingsView(tag: item.tag)
                .environmentObject(store)
                .presentationDetents([.large])
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Scelta dei tag di una sessione

/// Richiesta di modificare i tag: di una sessione (sostituzione) o di più sessioni (aggiunta).
struct TagEditorRequest: Identifiable {
    let id = UUID()
    let sessionIDs: Set<UUID>
    let initial: [String]
    let addOnly: Bool

    static func single(_ id: UUID, tags: [String]) -> TagEditorRequest {
        TagEditorRequest(sessionIDs: [id], initial: tags, addOnly: false)
    }

    static func batch(_ ids: Set<UUID>) -> TagEditorRequest {
        TagEditorRequest(sessionIDs: ids, initial: [], addOnly: true)
    }
}

struct TagEditorView: View {
    let title: String
    let footnote: String
    let onSave: ([String]) -> Void
    let onCancel: () -> Void

    @EnvironmentObject private var store: ApneaStore
    @State private var selected: [String]
    @State private var created: [String] = []
    @State private var newTag = ""
    /// Colore scelto per il prossimo tag creato.
    @State private var newColor: TagColor = .mint
    /// Colori dei tag creati qui, salvati solo con "Fine".
    @State private var createdColors: [String: TagColor] = [:]
    @State private var editing: TagManagerView.EditingTag?
    @FocusState private var fieldFocused: Bool

    init(title: String, footnote: String, initial: [String],
         onSave: @escaping ([String]) -> Void, onCancel: @escaping () -> Void) {
        self.title = title
        self.footnote = footnote
        self.onSave = onSave
        self.onCancel = onCancel
        _selected = State(initialValue: initial)
    }

    /// Tag esistenti più quelli appena creati, in ordine alfabetico.
    private var options: [String] {
        Tags.normalized(store.allTags + created + selected)
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var cleanNewTag: String {
        Tags.normalized([newTag]).first ?? ""
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        TextField(L("Nuovo tag, es. mattina", "New tag, e.g. morning"), text: $newTag)
                            .focused($fieldFocused)
                            .submitLabel(.done)
                            .onSubmit(addNewTag)
                            .onChange(of: newTag) { _, value in
                                if value.count > Tags.maxLength { newTag = String(value.prefix(Tags.maxLength)) }
                            }
                        Button(action: addNewTag) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                        }
                        .disabled(cleanNewTag.isEmpty)
                        .accessibilityLabel(L("Aggiungi il tag", "Add tag"))
                    }
                    TagColorPicker(selection: $newColor, size: 26, columns: 8)
                        .padding(.vertical, 4)
                        .accessibilityLabel(L("Colore del nuovo tag", "New tag color"))
                } footer: {
                    Text(footnote)
                }

                if !options.isEmpty {
                    Section(L("Tag", "Tags")) {
                        ForEach(options, id: \.self) { tag in
                            row(tag)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Annulla", "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Fine", "Done")) {
                        // Un tag scritto ma non ancora aggiunto vale lo stesso.
                        addNewTag()
                        // I colori dei tag nuovi si salvano solo se il tag resta su qualche sessione.
                        for (tag, color) in createdColors where Tags.contains(selected, tag) {
                            store.setColor(color, for: tag)
                        }
                        onSave(selected)
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(item: $editing) { item in
                TagSettingsView(tag: item.tag) { newName in
                    // Il tag rinominato o eliminato si aggiorna anche nella scelta in corso.
                    let wasSelected = Tags.contains(selected, item.tag)
                    selected.removeAll { $0.caseInsensitiveCompare(item.tag) == .orderedSame }
                    created.removeAll { $0.caseInsensitiveCompare(item.tag) == .orderedSame }
                    if let newName, wasSelected, !Tags.contains(selected, newName) { selected.append(newName) }
                }
                .environmentObject(store)
                .presentationDetents([.large])
            }
        }
        .tint(Theme.mint)
        .preferredColorScheme(.dark)
    }

    private func row(_ tag: String) -> some View {
        let isOn = Tags.contains(selected, tag)
        let saved = Tags.contains(store.allTags, tag)
        return Button {
            toggle(tag)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(color(for: tag).color)
                    .frame(width: 14, height: 14)
                Text(tag)
                    .foregroundStyle(.white)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.mint)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .swipeActions(edge: .trailing) {
            // Un tag appena scritto non è ancora salvato in nessuna sessione: si toglie e basta.
            if saved {
                Button(role: .destructive) {
                    selected.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
                    store.removeTagEverywhere(tag)
                } label: {
                    Label(L("Elimina", "Delete"), systemImage: "trash")
                }
                .tint(.red)
                Button {
                    editing = TagManagerView.EditingTag(tag: tag)
                } label: {
                    Label(L("Modifica", "Edit"), systemImage: "paintpalette")
                }
                .tint(Theme.cobalt)
            }
        }
    }

    private func toggle(_ tag: String) {
        if Tags.contains(selected, tag) {
            selected.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
        } else {
            selected.append(tag)
        }
    }

    private func color(for tag: String) -> TagColor {
        createdColors.first { $0.key.caseInsensitiveCompare(tag) == .orderedSame }?.value ?? store.color(for: tag)
    }

    private func addNewTag() {
        let tag = cleanNewTag
        guard !tag.isEmpty else { return }
        if !Tags.contains(options, tag) {
            created.append(tag)
            createdColors[tag] = newColor
        }
        if !Tags.contains(selected, tag) { selected.append(tag) }
        newTag = ""
    }
}

/// Mostra l'editor dei tag e salva il risultato nello storico.
private struct TagEditorModifier: ViewModifier {
    @Binding var request: TagEditorRequest?
    @EnvironmentObject private var store: ApneaStore

    func body(content: Content) -> some View {
        content.sheet(item: $request) { request in
            let count = request.sessionIDs.count
            TagEditorView(
                title: request.addOnly
                    ? (count == 1 ? L("Tag per 1 sessione", "Tags for 1 session") : L("Tag per \(count) sessioni", "Tags for \(count) sessions"))
                    : L("Tag della sessione", "Session tags"),
                footnote: request.addOnly
                    ? L("I tag scelti si aggiungono a quelli che le sessioni hanno già. Scorri un tag verso sinistra per modificarlo o eliminarlo.", "The chosen tags are added to the ones the sessions already have. Swipe a tag left to edit or delete it.")
                    : L("Tocca un tag per metterlo o toglierlo. Scorri verso sinistra per cambiarne nome e colore o eliminarlo.", "Tap a tag to add or remove it. Swipe left to change its name and color, or delete it."),
                initial: request.initial,
                onSave: { tags in
                    if request.addOnly {
                        store.addTags(tags, to: request.sessionIDs)
                    } else if let id = request.sessionIDs.first {
                        store.setTags(tags, for: id)
                    }
                    self.request = nil
                },
                onCancel: { self.request = nil }
            )
            .environmentObject(store)
            .presentationDetents([.medium, .large])
        }
    }
}

extension View {
    func tagEditor(_ request: Binding<TagEditorRequest?>) -> some View {
        modifier(TagEditorModifier(request: request))
    }
}

// MARK: - Scheda del dettaglio

/// Riquadro con titolo usato nelle pagine di dettaglio dello storico.
struct DetailCard<Trailing: View, Content: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    init(title: String,
         @ViewBuilder trailing: @escaping () -> Trailing,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                Spacer()
                trailing()
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}

extension DetailCard where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

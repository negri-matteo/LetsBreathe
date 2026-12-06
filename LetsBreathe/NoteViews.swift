import SwiftUI

// Nota libera su una sessione dello storico: scheda nel dettaglio ed editor a schermo intero.

/// Scheda "Nota" del dettaglio sessione. Il tocco su "Aggiungi"/"Modifica" apre l'editor.
struct NoteCard: View {
    let sessionID: UUID
    let note: String

    @State private var editing = false

    var body: some View {
        DetailCard(title: L("Nota", "Note"), trailing: {
            Button(note.isEmpty ? L("Aggiungi", "Add") : L("Modifica", "Edit")) { editing = true }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mint)
        }) {
            if note.isEmpty {
                Text(L("Nessuna nota. Scrivi com'è andata, come ti sentivi o cosa vuoi ricordare.",
                       "No note. Write how it went, how you felt or anything you want to remember."))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Text(note)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .sheet(isPresented: $editing) {
            NoteEditorView(sessionID: sessionID, initial: note)
        }
    }
}

struct NoteEditorView: View {
    let sessionID: UUID
    let initial: String

    static let maxLength = 1000

    @EnvironmentObject private var store: ApneaStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .focused($focused)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1))
                    .onChange(of: text) { _, value in
                        if value.count > Self.maxLength { text = String(value.prefix(Self.maxLength)) }
                    }

                HStack {
                    if !text.isEmpty {
                        Button(L("Cancella testo", "Clear text"), role: .destructive) { text = "" }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    Spacer()
                    Text("\(text.count)/\(Self.maxLength)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(AppBackground())
            .navigationTitle(L("Nota", "Note"))
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Annulla", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Salva", "Save")) {
                        store.setNote(text, for: sessionID)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                text = initial
                focused = true
            }
        }
        .tint(Theme.mint)
        .preferredColorScheme(.dark)
    }
}

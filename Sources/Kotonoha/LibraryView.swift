import SwiftUI

struct LibraryView: View {
  @Bindable var model: LibraryModel
  @State private var confirmDelete = false

  var body: some View {
    // A plain list beside the detail (Mail-style), not a sidebar: this list is content, not navigation.
    HStack(spacing: 0) {
      list.frame(width: 260)
      Divider()
      detail.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .searchable(text: $model.search, placement: .toolbar, prompt: tr("Word, reading or meaning"))
    .toolbar {
      ToolbarItem {
        Button {
          Task { await model.load() }
        } label: {
          Label(tr("Reload"), systemImage: "arrow.clockwise")
        }
        .keyboardShortcut("r", modifiers: .command)
        .help(tr("Reload from Anki (⌘R)"))
      }
    }
    .frame(minWidth: 720, minHeight: 460)
    .task { await model.load() }
  }

  @ViewBuilder private var list: some View {
    switch model.state {
    case .loading where model.notes.isEmpty:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let message):
      ContentUnavailableView(
        tr("Can't reach Anki"), systemImage: "exclamationmark.triangle", description: Text(message))
    default:
      if model.notes.isEmpty {
        ContentUnavailableView(
          tr("No words yet"), systemImage: "character.book.closed.ja",
          description: Text(tr("Words you add with ⌥Space appear here.")))
      } else if model.filtered.isEmpty {
        ContentUnavailableView.search(text: model.search)
      } else {
        List(
          model.filtered, selection: Binding(get: { model.selectedID }, set: { model.select($0) })
        ) {
          note in
          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
              Text(AnkiNote.plainText(note.field("Word"))).font(.headline)
              Text(AnkiNote.plainText(note.field("Reading"))).foregroundStyle(.secondary)
            }
            Text(AnkiNote.plainText(note.field(tr("Meaning")))).font(.caption).foregroundStyle(
              .secondary
            )
            .lineLimit(1)
          }
          .padding(.vertical, 2)
          .tag(note.id)
        }
      }
    }
  }

  @ViewBuilder private var detail: some View {
    if let note = model.selected {
      Form {
        Section {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(AnkiNote.plainText(note.field("Word"))).font(.system(size: 30, weight: .semibold))
            Text(AnkiNote.plainText(note.field("Reading"))).font(.title3).foregroundStyle(
              .secondary)
            Spacer()
            if let level = FormalityLevel(rawValue: note.field("FormalityLevel")) {
              FormalityBadge(level: level)
            }
          }
          LabeledContent(
            tr("Added"), value: note.added.formatted(date: .abbreviated, time: .shortened))
          LabeledContent(tr("Cards"), value: "\(note.cardCount)")
        }
        Section(tr("Card")) {
          TextField(tr("Meaning"), text: $model.draft.meaning, axis: .vertical)
          TextField(tr("Example"), text: $model.draft.example, axis: .vertical)
          TextField(tr("Translation"), text: $model.draft.exampleEN, axis: .vertical)
          TextField(tr("EN→JP hint"), text: $model.draft.hint, axis: .vertical)
        }
        Section {
          Toggle(tr("JP→EN card"), isOn: .constant(!note.field("JPEN").isEmpty)).disabled(true)
          Toggle(tr("EN→JP card"), isOn: $model.draft.enToJp)
            .disabled(!note.field("ENJP").isEmpty)
        } header: {
          Text(tr("Directions"))
        } footer: {
          Text(
            tr(
              "Ticking adds that card. Remove a card in Anki (Browse → delete, then Tools → Empty Cards)."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if let message = model.message {
          Text(message).foregroundStyle(message == tr("Saved.") ? .green : .orange)
        }
      }
      .formStyle(.grouped)
      .toolbar {
        ToolbarItemGroup {
          Button(tr("Open in Anki")) { Task { await model.showInAnki() } }
          Button(tr("Delete"), role: .destructive) { confirmDelete = true }
            .keyboardShortcut(.delete, modifiers: .command)
          Button(tr("Save")) { Task { await model.save() } }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!model.hasChanges)
        }
      }
      .confirmationDialog(
        tr(
          "Delete 「%@」 and its %d card(s)?", AnkiNote.plainText(note.field("Word")), note.cardCount),
        isPresented: $confirmDelete
      ) {
        Button(tr("Delete"), role: .destructive) { Task { await model.delete() } }
      } message: {
        Text(tr("Review history is lost. This can't be undone."))
      }
    } else {
      ContentUnavailableView(tr("Select a word"), systemImage: "sidebar.left")
    }
  }
}

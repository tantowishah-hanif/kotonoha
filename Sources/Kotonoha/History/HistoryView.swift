import SwiftUI

/// Every word looked up on this Mac (History ≠ Library: History is lookups, the Library is notes in Anki).
struct HistoryView: View {
  @Bindable var history: HistoryStore
  @Bindable var settings: AppSettings
  var openWord: (String) -> Void = { _ in }
  @State private var search = ""
  @State private var selectedID: UUID?
  @State private var confirmClear = false
  @State private var revealedID: UUID?

  private var filtered: [HistoryEntry] { history.search(search) }
  private var selected: HistoryEntry? { history.entries.first { $0.id == selectedID } }

  var body: some View {
    HStack(spacing: 0) {
      list.frame(width: 260)
      Divider()
      detail.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .searchable(text: $search, placement: .toolbar, prompt: tr("Word, reading or meaning"))
    .toolbar {
      ToolbarItem {
        Button(tr("Clear All…"), role: .destructive) { confirmClear = true }
          .disabled(history.entries.isEmpty)
      }
    }
    .confirmationDialog(tr("Clear all History?"), isPresented: $confirmClear) {
      Button(tr("Clear All"), role: .destructive) {
        history.clear()
        selectedID = nil
      }
    } message: {
      Text(tr("Your Anki cards aren't affected."))
    }
    .frame(minWidth: 680, minHeight: 420)
    .onAppear { if selectedID == nil { selectedID = history.entries.first?.id } }
  }

  @ViewBuilder private var list: some View {
    if !settings.keepHistory && history.entries.isEmpty {
      ContentUnavailableView(
        tr("History is off"), systemImage: "clock.badge.xmark",
        description: Text(tr("Turn on “Keep history” in Settings.")))
    } else if history.entries.isEmpty {
      ContentUnavailableView(
        tr("No history yet"), systemImage: "clock",
        description: Text(tr("Words you look up appear here.")))
    } else if filtered.isEmpty {
      ContentUnavailableView.search(text: search)
    } else {
      List(filtered, selection: $selectedID) { entry in
        VStack(alignment: .leading, spacing: 2) {
          HStack(alignment: .firstTextBaseline) {
            Text(entry.word).font(.headline)
            if entry.reading != entry.word { Text(entry.reading).foregroundStyle(.secondary) }
            Spacer()
            Text(entry.lastLookedUp, format: .relative(presentation: .numeric))
              .font(.caption2).foregroundStyle(.tertiary)
          }
          Text(entry.explanation.meaningEn).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 2)
        .tag(entry.id)
      }
    }
  }

  @ViewBuilder private var detail: some View {
    if let entry = selected {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          WordHeader(
            word: entry.word, reading: entry.reading, level: entry.explanation.formalityLevel)
          Text(entry.explanation.meaningEn).font(.title3)
          if !entry.explanation.example.ja.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text(tr("EXAMPLE")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                SourceTag(entry.aiExample ? "i+1 · AI" : "Tatoeba")
              }
              BoldExampleText(entry.explanation.example.ja)
              if !settings.hideTranslation || revealedID == entry.id {
                Text(entry.explanation.example.en).foregroundStyle(.secondary)
              } else {
                Button {
                  revealedID = entry.id
                } label: {
                  Label(tr("Show translation"), systemImage: "eye")
                }
                .buttonStyle(.link)
                .font(.callout)
              }
            }
            .padding(10)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
          }
          Text(
            tr(
              "Looked up %d time(s), last %@", entry.lookups,
              entry.lastLookedUp.formatted(date: .abbreviated, time: .shortened))
          )
          .font(.caption).foregroundStyle(.secondary)
          HStack {
            Button(tr("Open in Panel")) { openWord(entry.word) }
              .buttonStyle(.borderedProminent)
            Button(tr("Delete"), role: .destructive) { delete(entry) }
              .keyboardShortcut(.delete, modifiers: .command)
          }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
      }
    } else {
      ContentUnavailableView(tr("Select a word"), systemImage: "sidebar.left")
    }
  }

  /// Deletes the entry and selects its neighbour, so the detail doesn't go blank.
  private func delete(_ entry: HistoryEntry) {
    let index = filtered.firstIndex { $0.id == entry.id } ?? 0
    history.remove(id: entry.id)
    let remaining = filtered
    selectedID = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
  }
}

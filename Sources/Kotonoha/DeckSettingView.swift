import SwiftUI

/// Settings → Kotonoha deck: where new cards go. Changing it moves Kotonoha's own cards in Anki (ADR 0007).
struct DeckSettingView: View {
  @Bindable var app: AppState
  @State private var group: String = ""
  @State private var name: String = ""
  @State private var moving = false
  @State private var message: (text: String, isError: Bool)?
  @State private var confirm: AnkiClient.DeckInfo?

  private var settings: AppSettings { app.settings }
  private var ankiReady: Bool { app.setup.anki == nil }

  /// Every deck can be the group, except Kotonoha's current deck and its subdecks.
  private var groups: [String] {
    let current = settings.deck.lowercased()
    return app.deckStats.map(\.name).filter {
      $0.lowercased() != current && !$0.lowercased().hasPrefix(current + "::")
    }
  }

  private var target: Result<String, DeckName.Problem> {
    Result { () throws(DeckName.Problem) in
      try DeckName.make(group: group.isEmpty ? nil : group, name: name)
    }
  }

  private var isCurrent: Bool {
    (try? target.get())?.caseInsensitiveCompare(settings.deck) == .orderedSame
  }

  var body: some View {
    Section {
      LabeledContent(tr("New cards go to")) {
        Text(settings.deck).textSelection(.enabled)
      }
      Picker(tr("Group"), selection: $group) {
        Text(tr("Top level")).tag("")
        ForEach(groups, id: \.self) { deck in
          Text(deck).tag(deck)
        }
      }
      TextField(tr("Deck name"), text: $name)
      HStack {
        switch target {
        case .success(let path):
          Text(tr("Move to: %@", path)).font(.callout).foregroundStyle(.secondary)
            .lineLimit(1).truncationMode(.middle)
        case .failure(let problem):
          Label(tr(problem.message), systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.orange)
        }
        Spacer()
        if moving { ProgressView().controlSize(.small) }
        Button(tr("Move")) { Task { await check() } }
          .disabled(!ankiReady || moving || isCurrent || (try? target.get()) == nil)
      }
      if let message {
        Text(message.text).font(.caption)
          .foregroundStyle(message.isError ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
      }
      if !ankiReady {
        Text(tr("Open Anki to change the deck.")).font(.caption).foregroundStyle(.secondary)
      }
    } header: {
      Text(tr("Kotonoha deck"))
    } footer: {
      Text(
        tr(
          "Moving takes Kotonoha's own cards (with their review history) to the new deck. Other cards and decks are never changed. The old deck is removed only if Kotonoha created it and it's left empty."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    .onAppear(perform: resetFields)
    .onChange(of: settings.deck) { resetFields() }
    .confirmationDialog(
      tr("Use “%@”?", confirm?.name ?? ""), isPresented: confirmBinding, titleVisibility: .visible
    ) {
      Button(tr("Move Kotonoha's cards there")) {
        if let info = confirm { Task { await move(to: info.name) } }
      }
      Button(tr("Cancel"), role: .cancel) {}
    } message: {
      Text(
        tr(
          "This deck already has %d other cards. Kotonoha only adds its own cards and won't change the others.",
          confirm?.otherCards ?? 0))
    }
  }

  private var confirmBinding: Binding<Bool> {
    Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })
  }

  private func resetFields() {
    let parts = DeckName.split(settings.deck)
    group = parts.group ?? ""
    name = parts.name
  }

  /// An existing deck with other cards asks first; a new, empty or Kotonoha-only deck moves right away.
  private func check() async {
    guard let path = try? target.get() else { return }
    moving = true
    defer { moving = false }
    do {
      let info = try await app.anki.deckInfo(path)
      if info.exists, info.otherCards > 0 {
        confirm = info
      } else {
        await move(to: info.name)
      }
    } catch {
      message = (tr("Couldn't reach Anki. Nothing was changed."), true)
    }
  }

  private func move(to path: String) async {
    confirm = nil
    moving = true
    defer { moving = false }
    let old = settings.deck
    do {
      let result = try await app.changeDeck(to: path)
      var text = tr("Moved %d card(s) to %@.", result.moved, result.deck)
      text +=
        " "
        + (result.removedOldDeck
          ? tr("Removed the empty deck %@.", old)
          : tr("Kept %@ (it isn't empty, has subdecks, or wasn't created by Kotonoha).", old))
      message = (text, false)
    } catch {
      message = (tr("Couldn't move the cards: %@", error.localizedDescription), true)
    }
  }
}

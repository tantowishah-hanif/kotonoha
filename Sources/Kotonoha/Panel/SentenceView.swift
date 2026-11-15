import SwiftUI

/// Extraction: a copied sentence's on-device translation and its dictionary words, to open as panels.
struct SentenceView: View {
  let model: PanelModel
  let candidates: [WordExtractor.Candidate]
  let phrase: String?
  let openWords: ([String]) -> Void
  @FocusState private var listFocused: Bool

  /// Up to 6 words show in full; a longer list scrolls at about 6 rows (the Word preview sits below).
  private static let visibleCandidates = 6

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let phrase {
        Label(
          tr("「%@」 isn't one dictionary word. Words in it:", phrase),
          systemImage: "text.magnifyingglass"
        )
        .font(.headline)
      } else {
        Label(tr("Words in this sentence"), systemImage: "text.magnifyingglass").font(.headline)
      }
      SentenceTranslationView(model: model)
      Text(tr("Done on this Mac. The sentence isn't sent to AI or saved."))
        .font(.caption).foregroundStyle(.secondary)
      if candidates.isEmpty {
        Text(tr("No dictionary words found in this sentence.")).foregroundStyle(.secondary)
      } else {
        candidateList
          .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
          .overlay {
            if listFocused {
              RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.6))
            }
          }
          .focusable()
          .focusEffectDisabled()
          .focused($listFocused)
          .onKeyPress(keys: [.upArrow, .downArrow, .space, .return], action: handleKey)
          .onChange(of: model.listFocusRequest) { listFocused = true }
        if let content = model.wordPreview {
          WordPreview(model: model, content: content, open: { openWords([$0]) })
        }
        openBar
      }
      if let phrase, model.app.settings.aiEnabled {
        if model.canAskAI {
          Button(tr("Ask AI about 「%@」", phrase)) { model.askAIAnyway() }
            .buttonStyle(.link)
            .font(.callout)
        } else {
          Label(
            tr("Only single words go to AI. Open the words above instead."), systemImage: "lock"
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  /// The height comes from the row count, not from measuring the content: measuring inside this self-sizing
  /// panel loops layout.
  @ViewBuilder private var candidateList: some View {
    let rows = VStack(alignment: .leading, spacing: 6) {
      ForEach(candidates) { candidate in
        CandidateRow(model: model, candidate: candidate, open: { openWords([$0]) })
      }
    }
    .padding(10)
    if candidates.count > Self.visibleCandidates {
      ScrollView {
        rows.frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(height: CGFloat(Self.visibleCandidates) * 28 + 16)
    } else {
      rows
    }
  }

  /// In the focused list: ↑/↓ move the Word preview, Space ticks it, Return opens it (⌘Return stays with
  /// "Open N").
  private func handleKey(_ press: KeyPress) -> KeyPress.Result {
    // Arrow keys carry .numericPad/.function; only real modifiers mean another shortcut.
    guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]) else {
      return .ignored
    }
    switch press.key {
    case .upArrow: model.moveHighlight(by: -1)
    case .downArrow: model.moveHighlight(by: 1)
    case .space:
      guard let candidate = model.wordPreview?.candidate else { return .ignored }
      model.toggle(candidate)
    case .return:
      guard let candidate = model.wordPreview?.candidate else { return .ignored }
      openWords([candidate.word])
    default: return .ignored
    }
    return .handled
  }

  private var openBar: some View {
    HStack {
      Text(
        model.app.settings.aiEnabled
          ? tr(
            "Up to %d at a time; each opens a panel and asks AI for an example.",
            PanelModel.maxWordsToOpen)
          : tr("Up to %d at a time; each opens a panel.", PanelModel.maxWordsToOpen)
      )
      .font(.caption).foregroundStyle(.secondary)
      Spacer()
      Button {
        openWords(model.wordsToOpen)
      } label: {
        HStack(spacing: 6) {
          Text(tr("Open %d", model.wordsToOpen.count))
          KeyHint("⌘↩", onAccent: true)
        }
      }
      .buttonStyle(.borderedProminent)
      .keyboardShortcut(.return, modifiers: .command)
      .disabled(model.wordsToOpen.isEmpty)
    }
  }
}

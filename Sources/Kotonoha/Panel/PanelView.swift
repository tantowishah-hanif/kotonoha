import SwiftUI

/// The ⌥Space panel: search field, the lookup's result, and the footer.
struct PanelView: View {
  @Bindable var model: PanelModel
  var openSettings: () -> Void = {}
  var openLibrary: () -> Void = {}
  var openHistory: () -> Void = {}
  /// Opens one panel per word (from an extracted sentence); those lookups aren't saved to History.
  var openWords: ([String]) -> Void = { _ in }
  /// Opens a panel that extracts the words of a sentence (the Example's "Words in this sentence").
  var extractSentence: (String) -> Void = { _ in }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      // Its own view, so keystrokes re-render only the field and not the result below it.
      PanelSearchField(model: model)
      content
        .animation(.easeOut(duration: 0.2), value: model.lookup)
      PanelFooter(
        model: model, openSettings: openSettings, openLibrary: openLibrary,
        openHistory: openHistory)
    }
    .padding(16)
    .frame(width: 460)
    .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var content: some View {
    switch model.lookup {
    case .idle:
      if let notice = model.notice {
        PanelNoticeView(model: model, notice: notice)
      } else {
        emptyState
      }
    case .blocked(let message):
      Label(message, systemImage: "hand.raised").foregroundStyle(.orange)
    case .name(let word, let type):
      Label(
        tr("「%@」 is a name (%@), so it isn't explained.", word, type),
        systemImage: "person.text.rectangle"
      )
      .foregroundStyle(.secondary)
    case .notFound(let word):
      notFound(word)
    case .found(let matched, let entries):
      VStack(alignment: .leading, spacing: 12) {
        if entries.count > 1 { EntryPicker(model: model, entries: entries, matched: matched) }
        WordResultView(model: model, extractSentence: extractSentence)
      }
      .transition(.opacity)
    case .sentence(let candidates, let phrase):
      SentenceView(model: model, candidates: candidates, phrase: phrase, openWords: openWords)
        .transition(.opacity)
    }
  }

  private var emptyState: some View {
    VStack(spacing: 8) {
      Image(systemName: "character.book.closed.ja").font(.system(size: 28)).foregroundStyle(
        .tertiary)
      HStack(spacing: 4) {
        Text(tr("Copy a Japanese word or sentence, then press"))
        KeyHint("⌥ Space")
      }
      .font(.callout)
      .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 18)
  }

  private func notFound(_ word: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(tr("「%@」 isn't in the dictionary.", word), systemImage: "book.closed")
        .foregroundStyle(.secondary)
      if model.draft != nil {
        WordResultView(model: model, extractSentence: extractSentence)
      } else if model.app.settings.aiEnabled {
        HStack {
          Button(tr("Ask AI")) { model.askAIAnyway() }
            .disabled(model.isAIRunning)
          Text(tr("AI explains it from scratch (~10 s).")).font(.caption)
            .foregroundStyle(.secondary)
        }
        AIStatusView(progress: model.ai)
      } else {
        Text(
          tr("Turn on AI in Settings to ask about words that aren't in the dictionary.")
        )
        .font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

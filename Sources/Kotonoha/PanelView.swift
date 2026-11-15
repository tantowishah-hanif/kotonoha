import AppKit
import SwiftUI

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
      searchField
      content
        .animation(.easeOut(duration: 0.2), value: model.lookup)
      footer
    }
    .padding(16)
    .frame(width: 460)
    .fixedSize(horizontal: false, vertical: true)
  }

  private var searchField: some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        .padding(.top, 3)
      // TextKit 1 view: SwiftUI's text fields (TextKit 2) balance wrapped lines and leave the right side empty.
      // Grows with the text up to 3 lines, then scrolls. Return looks up; Shift-Return adds a line break.
      SearchTextView(
        text: $model.copiedText, isComposing: $model.isComposing, onSubmit: { model.lookUp() }
      )
      .frame(height: SearchFieldMetrics.height(for: model.copiedText))
      .overlay(alignment: .topLeading) {
        if model.showsPlaceholder {
          Text(tr("Japanese word or sentence"))
            .font(.title3)
            .foregroundStyle(.tertiary)
            .padding(.leading, SearchFieldMetrics.textInset)
            .allowsHitTesting(false)
        }
      }
      .onChange(of: model.copiedText) { model.textChanged() }
      Button {
        model.copiedText = ""
        model.lookUp()
      } label: {
        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
      }
      .buttonStyle(.plain)
      .help(tr("Clear"))
      .padding(.top, 3)
      .opacity(model.copiedText.isEmpty ? 0 : 1)
      .disabled(model.copiedText.isEmpty)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
  }

  @ViewBuilder private var content: some View {
    switch model.lookup {
    case .idle:
      emptyState
    case .blocked(let message):
      Label(message, systemImage: "hand.raised").foregroundStyle(.orange)
    case .name(let word, let type):
      Label(
        tr("「%@」 is a name (%@), so it isn't explained.", word, type),
        systemImage: "person.text.rectangle"
      )
      .foregroundStyle(.secondary)
    case .notFound(let word):
      VStack(alignment: .leading, spacing: 10) {
        Label(tr("「%@」 isn't in the dictionary.", word), systemImage: "book.closed")
          .foregroundStyle(.secondary)
        if model.draft != nil {
          result
        } else if model.app.settings.aiEnabled {
          HStack {
            Button(tr("Ask AI")) { model.askAIAnyway() }
              .disabled(isRunning)
            Text(tr("AI explains it from scratch (~10 s).")).font(.caption)
              .foregroundStyle(.secondary)
          }
          aiStatus
        } else {
          Text(
            tr("Turn on AI in Settings to ask about words that aren't in the dictionary.")
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
    case .found(let matched, let entries):
      VStack(alignment: .leading, spacing: 12) {
        if entries.count > 1 { entryPicker(entries, matched: matched) }
        result
      }
      .transition(.opacity)
    case .sentence(let candidates, let phrase):
      sentenceView(candidates, phrase: phrase)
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

  private func entryPicker(_ entries: [DictionaryEntry], matched: String) -> some View {
    Picker(
      tr("Entry"),
      selection: Binding(
        get: { model.selectedEntryID ?? entries[0].id },
        set: { model.select(entryID: $0) })
    ) {
      ForEach(entries) { entry in
        let word = entry.word(matching: matched)
        Text("\(word)【\(entry.reading(for: word))】 \(entry.meaning(maxSenses: 1))").tag(entry.id)
      }
    }
    .pickerStyle(.radioGroup)
    .labelsHidden()
  }

  @ViewBuilder private var result: some View {
    if let draft = model.draft {
      VStack(alignment: .leading, spacing: 12) {
        WordHeader(word: draft.dictionaryForm, reading: draft.reading, level: draft.formalityLevel)
        VStack(alignment: .leading, spacing: 2) {
          Text(draft.meaningEn).font(.title3)
          if model.app.settings.effectiveExplanationLanguage == .japanese,
            !model.englishGloss.isEmpty, model.englishGloss != draft.meaningEn
          {
            Text(model.englishGloss).font(.callout).foregroundStyle(.secondary)
          }
        }
        exampleBlock(draft)
        if model.directions.enToJp, !draft.hint.isEmpty {
          Label(tr("EN→JP hint: %@", draft.hint), systemImage: "lightbulb")
            .font(.callout).foregroundStyle(.secondary)
        }
        addBar
      }
      .textSelection(.enabled)
    }
  }

  @ViewBuilder private func exampleBlock(_ draft: Explanation) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Text(tr("EXAMPLE")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        Spacer()
        if model.fromHistory {
          SourceTag(tr("From history"))
          if model.app.settings.aiEnabled {
            Button(tr("Regenerate")) { model.regenerate() }
              .buttonStyle(.link).font(.caption2)
          }
        }
        switch model.exampleSource {
        case .tatoeba: SourceTag("Tatoeba")
        case .ai: SourceTag("i+1 · AI")
        case .none: EmptyView()
        }
      }
      if draft.example.ja.isEmpty {
        Text(
          isRunning
            ? tr("AI is writing an example…") : tr("No example in the dictionary for this word.")
        )
        .foregroundStyle(.tertiary)
      } else {
        Text(Self.boldExample(draft.example.ja)).font(.title3)
        if !draft.example.en.isEmpty {
          if model.showsTranslation {
            Text(draft.example.en).foregroundStyle(.secondary)
              .transition(.opacity)
          } else {
            Button {
              withAnimation(.easeOut(duration: 0.2)) { model.translationRevealed = true }
            } label: {
              Label(tr("Show translation"), systemImage: "eye")
            }
            .buttonStyle(.link)
            .font(.callout)
            .keyboardShortcut("t", modifiers: .command)
            .help(tr("Show translation") + " (⌘T)")
          }
        }
        Button {
          extractSentence(Self.plain(draft.example.ja))
        } label: {
          Label(tr("Words in this sentence"), systemImage: "text.magnifyingglass")
        }
        .buttonStyle(.link)
        .font(.caption)
      }
      aiStatus
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    .animation(.easeOut(duration: 0.25), value: model.exampleSource)
  }

  @ViewBuilder private var aiStatus: some View {
    switch model.ai {
    case .running(let since):
      TimelineView(.periodic(from: since, by: 0.5)) { context in
        HStack(spacing: 6) {
          ProgressView().controlSize(.mini)
          Text(
            tr(
              "AI is writing an example… %@s",
              String(format: "%.0f", context.date.timeIntervalSince(since))))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(
        .orange)
    case .idle, .done:
      EmptyView()
    }
  }

  // MARK: Extracted sentence

  @ViewBuilder private func sentenceView(_ candidates: [WordExtractor.Candidate], phrase: String?)
    -> some View
  {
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
      translationBlock
      Text(tr("Done on this Mac. The sentence isn't sent to AI or saved."))
        .font(.caption).foregroundStyle(.secondary)
      if candidates.isEmpty {
        Text(tr("No dictionary words found in this sentence.")).foregroundStyle(.secondary)
      } else {
        candidateList(candidates)
          .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        HStack {
          Text(
            tr(
              "Up to %d at a time; each opens a panel%@.", PanelModel.maxWordsToOpen,
              model.app.settings.aiEnabled ? tr(" and asks AI for an example") : "")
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

  /// The sentence's on-device translation, above its words.
  @ViewBuilder private var translationBlock: some View {
    if model.sentenceTranslation != .idle {
      VStack(alignment: .leading, spacing: 6) {
        Label(tr("Translation"), systemImage: "character.bubble")
          .font(.caption).foregroundStyle(.secondary)
        switch model.sentenceTranslation {
        case .idle: EmptyView()
        case .running:
          HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(tr("Translating on this Mac…")).foregroundStyle(.secondary)
          }
        case .done(let text):
          if model.showsTranslation {
            Text(text).font(.title3).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
              .transition(.opacity)
          } else {
            Button {
              withAnimation(.easeOut(duration: 0.2)) { model.translationRevealed = true }
            } label: {
              Label(tr("Show translation"), systemImage: "eye")
            }
            .buttonStyle(.link)
            .font(.callout)
            .keyboardShortcut("t", modifiers: .command)
            .help(tr("Show translation") + " (⌘T)")
          }
        case .needsDownload(let waiting):
          Text(
            waiting
              ? tr("Waiting for Japanese and English to finish downloading…")
              : tr(
                "To translate on this Mac, download Japanese and English once in System Settings → Language & Region → Translation Languages."
              )
          )
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          Button(waiting ? tr("Open System Settings") : tr("Download Languages…")) {
            model.downloadTranslationLanguages()
          }
          .controlSize(.small)
        case .unavailable(let message):
          Text(message).font(.callout).foregroundStyle(.secondary)
        }
      }
      .padding(10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
  }

  /// Up to 10 words show in full; a longer list scrolls at about 10 rows. The height comes from the row
  /// count, not from measuring the content: measuring inside this self-sizing panel loops layout.
  @ViewBuilder private func candidateList(_ candidates: [WordExtractor.Candidate]) -> some View {
    let rows = VStack(alignment: .leading, spacing: 6) {
      ForEach(candidates) { candidate in
        candidateRow(candidate)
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

  private static let visibleCandidates = 10

  private func candidateRow(_ candidate: WordExtractor.Candidate) -> some View {
    let isSelected = model.selectedCandidates.contains(candidate.id)
    let isFull = model.selectedCandidates.count >= PanelModel.maxWordsToOpen
    return Toggle(isOn: Binding(get: { isSelected }, set: { _ in model.toggle(candidate) })) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(candidate.word).font(.body.weight(.medium))
        if candidate.reading != candidate.word {
          Text(candidate.reading).font(.caption).foregroundStyle(.secondary)
        }
        Text(candidate.meaning).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength: 4)
        statusTag(model.candidateStatus[candidate.id] ?? .checking)
      }
    }
    .disabled(!isSelected && isFull)
  }

  @ViewBuilder private func statusTag(_ status: PanelModel.CandidateStatus) -> some View {
    switch status {
    case .checking: ProgressView().controlSize(.mini)
    case .new: SourceTag(tr("New"))
    case .known: SourceTag(tr("Known"))
    case .inAnki(let deck):
      SourceTag(tr("In %@", deck.components(separatedBy: "::").last ?? deck))
    }
  }

  // MARK: Add

  private var addBar: some View {
    VStack(alignment: .leading, spacing: 6) {
      Divider()
      HStack(spacing: 12) {
        Toggle(tr("JP→EN"), isOn: $model.directions.jpToEn)
        Toggle(tr("EN→JP"), isOn: $model.directions.enToJp)
        Spacer()
        Button {
          model.addToAnki()
        } label: {
          HStack(spacing: 6) {
            Text(model.add == .adding ? tr("Adding…") : tr("Add to Anki"))
            KeyHint("⌘↩", onAccent: true)
          }
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!model.canAdd)
      }
      status
    }
  }

  @ViewBuilder private var status: some View {
    switch model.add {
    case .added(let message):
      Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(
        .callout)
    case .idle, .adding:
      switch model.duplicate {
      case .blocked(let deck):
        Label(
          tr("Already in %@", deck.components(separatedBy: "::").last ?? deck),
          systemImage: "checkmark.circle"
        )
        .foregroundStyle(.secondary).font(.callout)
      case .otherReadings(let readings):
        Label(
          tr("Same word with another reading in Anki: %@", readings.joined(separator: ", ")),
          systemImage: "info.circle"
        ).foregroundStyle(.secondary).font(.callout)
      case .unavailable:
        Label(tr("Couldn't check Anki for duplicates."), systemImage: "questionmark.circle")
          .foregroundStyle(.secondary).font(.callout)
      case .checking, .none:
        EmptyView()
      }
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(
        [model.app.setup.dictionary, model.app.setup.claude, model.app.setup.anki].compactMap {
          $0
        },
        id: \.self
      ) { problem in
        Label(problem, systemImage: "wrench.adjustable").font(.caption).foregroundStyle(.orange)
      }
      HStack(spacing: 12) {
        Text(
          model.app.settings.aiEnabled
            ? tr("AI on · only the word and its dictionary entry are sent")
            : tr("AI off · everything stays on this Mac")
        )
        .lineLimit(2)
        Spacer()
        footerButton(tr("History"), key: "⌘Y", action: openHistory)
          .keyboardShortcut("y", modifiers: .command)
        footerButton(tr("Library"), key: "⌘L", action: openLibrary)
          .keyboardShortcut("l", modifiers: .command)
        footerButton(tr("Settings"), key: "⌘,", action: openSettings)
          .keyboardShortcut(",", modifiers: .command)
      }
      .buttonStyle(.plain)
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }

  private func footerButton(_ title: String, key: String, action: @escaping () -> Void) -> some View
  {
    Button(action: action) {
      HStack(spacing: 3) {
        Text(title)
        KeyHint(key)
      }
    }
  }

  private var isRunning: Bool {
    if case .running = model.ai { return true }
    return false
  }

  static func plain(_ sentence: String) -> String {
    sentence.replacingOccurrences(of: "<b>", with: "").replacingOccurrences(of: "</b>", with: "")
  }

  /// Renders `<b>…</b>` as bold accent text; anything else is shown as plain text.
  static func boldExample(_ sentence: String) -> AttributedString {
    guard let parts = BoldExample.split(sentence) else { return AttributedString(plain(sentence)) }
    var bold = AttributedString(parts.bold)
    bold.font = .title3.bold()
    bold.foregroundColor = .orange
    return AttributedString(parts.before) + bold + AttributedString(parts.after)
  }
}

/// Sizes the search editor from its text (a plain measurement, so no layout feedback loop).
enum SearchFieldMetrics {
  static let maxLines = 3
  /// NSTextView's default line fragment padding: the text starts this far in.
  static let textInset: CGFloat = 5
  /// 460 panel − 2×16 padding − 2×10 field padding − 16 icon − 2×8 spacing − 16 clear button − 2×inset.
  static let textWidth: CGFloat = 330

  private static var font: NSFont { NSFont.preferredFont(forTextStyle: .title3) }
  private static var lineHeight: CGFloat { NSLayoutManager().defaultLineHeight(for: font) }

  static func lines(for text: String) -> Int {
    guard !text.isEmpty else { return 1 }
    let rect = (text as NSString).boundingRect(
      with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
    return min(maxLines, max(1, Int((rect.height / lineHeight).rounded(.up))))
  }

  static func height(for text: String) -> CGFloat {
    CGFloat(lines(for: text)) * lineHeight
  }
}

/// Word, Reading and Formality badge. Short words sit on one line; long ones (ソフトウェアエンジニア) get their
/// own line, shrinking to fit rather than breaking mid-word. A reading identical to the word is not repeated.
struct WordHeader: View {
  let word: String
  let reading: String
  let level: FormalityLevel

  private var showsReading: Bool {
    !reading.isEmpty && reading != word
      && reading.applyingTransform(.hiraganaToKatakana, reverse: false) != word
  }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        wordText.fixedSize()
        if showsReading { readingText.fixedSize() }
        Spacer(minLength: 8)
        FormalityBadge(level: level)
      }
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline) {
          if showsReading { readingText }
          Spacer(minLength: 8)
          FormalityBadge(level: level)
        }
        wordText.lineLimit(1).minimumScaleFactor(0.45)
      }
    }
  }

  private var wordText: some View {
    Text(word).font(.system(size: 34, weight: .semibold))
  }

  private var readingText: some View {
    Text(reading).font(.title3).foregroundStyle(.secondary)
  }
}

/// Small rounded key-cap hint shown next to actions.
struct KeyHint: View {
  let keys: String
  var onAccent = false

  init(_ keys: String, onAccent: Bool = false) {
    self.keys = keys
    self.onAccent = onAccent
  }

  var body: some View {
    Text(keys)
      .font(.system(size: 10, weight: .medium))
      .padding(.horizontal, 5)
      .padding(.vertical, 1)
      .background(
        RoundedRectangle(cornerRadius: 4).fill(
          onAccent ? .white.opacity(0.2) : .secondary.opacity(0.12))
      )
      .opacity(onAccent ? 0.9 : 0.8)
  }
}

struct SourceTag: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text).font(.caption2).foregroundStyle(.secondary)
      .padding(.horizontal, 6).padding(.vertical, 1)
      .background(Capsule().strokeBorder(.secondary.opacity(0.4)))
      .fixedSize()
  }
}

struct FormalityBadge: View {
  let level: FormalityLevel

  var body: some View {
    Text(tr(level.rawValue))
      .font(.caption.weight(.semibold))
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
      .background(Capsule().strokeBorder(color))
      .foregroundStyle(color)
      .fixedSize()
  }

  private var color: Color {
    switch level {
    case .casual: .green
    case .neutral: .secondary
    case .polite: .blue
    case .humble: .purple
    case .respectful: .pink
    }
  }
}

/// Floating panel that keeps focus for typing and closes on Esc.
final class KotonohaPanel: NSPanel {
  override var canBecomeKey: Bool { true }

  override func cancelOperation(_ sender: Any?) {
    close()
  }
}

import SwiftUI

struct SettingsView: View {
  @Bindable var app: AppState
  @Bindable var settings: AppSettings
  @State private var refreshingKnownWords = false
  @State private var loginItem = LoginItem.state

  var body: some View {
    Form {
      generalSection
      aiSection
      historySection
      DeckSettingView(app: app)
      decksSection
      fieldsSection
      Section(tr("About")) {
        Text(
          tr(
            "Dictionary: JMdict and JMnedict © EDRDG (CC BY-SA 4.0). Example sentences: Tatoeba (CC BY 2.0 FR)."
          )
        )
        .font(.caption).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
    .frame(width: 580, height: 680)
    .task { if app.deckStats.isEmpty { await app.refreshAnki() } }
    // The switch can also be flipped in System Settings → Login Items.
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    {
      _ in loginItem = LoginItem.state
    }
  }

  private var generalSection: some View {
    Section(tr("General")) {
      Picker(tr("App language"), selection: $settings.appLanguage) {
        Text(tr("System")).tag(AppLanguage.system)
        Text("English").tag(AppLanguage.english)
        Text("日本語").tag(AppLanguage.japanese)
      }
      Toggle(
        isOn: Binding(
          get: { loginItem != .off },
          set: { on in
            try? LoginItem.set(on)
            UserDefaults.standard.set(true, forKey: LoginItem.configuredKey)
            loginItem = LoginItem.state
          })
      ) {
        VStack(alignment: .leading, spacing: 2) {
          Text(tr("Open at login"))
          if !LoginItem.isAvailable {
            Text(tr("Only the installed app can open at login."))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      .disabled(!LoginItem.isAvailable)
      if loginItem == .needsApproval {
        HStack {
          Label(
            tr("Turned off in System Settings → Login Items."),
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
          Spacer()
          Button(tr("Open Login Items Settings")) { LoginItem.openLoginItemsSettings() }
        }
        .font(.callout)
      }
      Toggle(isOn: $settings.hideTranslation) {
        VStack(alignment: .leading, spacing: 2) {
          Text(tr("Hide example translations"))
          Text(tr("Try reading the example first; click “Show translation” (⌘T) to see it."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var historySection: some View {
    Section {
      Toggle(isOn: $settings.keepHistory) {
        VStack(alignment: .leading, spacing: 2) {
          Text(tr("Keep history"))
          Text(
            tr(
              "Words you look up (never sentences) are kept on this Mac, so reopening one is instant and needs no AI call. Words opened from an extracted sentence aren't kept."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
      HStack {
        Text(tr("%d word(s) in History", app.history.entries.count))
        Spacer()
        Button(tr("Clear History"), role: .destructive) { app.history.clear() }
          .disabled(app.history.entries.isEmpty)
      }
    } header: {
      Text(tr("History"))
    }
  }

  private var aiSection: some View {
    Section {
      Toggle(isOn: $settings.aiEnabled) {
        VStack(alignment: .leading, spacing: 2) {
          Text(tr("Use AI for i+1 examples"))
          Text(
            tr(
              "AI writes an example using only words you already know, plus a hint for EN→JP cards. Only the word and its dictionary entry are sent. Off: everything stays on this Mac."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
      .onChange(of: settings.aiEnabled) { Task { await app.checkSetup() } }
      Picker(selection: $settings.explanationLanguage) {
        Text(tr("English")).tag(ExplanationLanguage.english)
        Text(tr("Japanese (日本語で説明)")).tag(ExplanationLanguage.japanese)
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(tr("Explanation language"))
          Text(
            tr(
              "Japanese: definitions from Japanese Wiktionary on this Mac, examples without translation. With AI on, AI writes a definition only for words it doesn't have."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
      .onChange(of: settings.explanationLanguage) { app.checkDefinitions() }
      if let problem = app.setup.dictionary, settings.explanationLanguage == .japanese {
        Label(problem, systemImage: "wrench.adjustable").foregroundStyle(.orange).font(.callout)
      }
      if settings.aiEnabled {
        if let problem = app.setup.claude {
          Label(problem, systemImage: "wrench.adjustable").foregroundStyle(.orange).font(.callout)
        } else {
          Label(tr("AI is ready."), systemImage: "checkmark.circle").foregroundStyle(
            .green
          )
          .font(.callout)
        }
        HStack {
          Text(
            app.knownWordCount.map { tr("%@ known words from your decks", $0.formatted()) }
              ?? tr("Known words not loaded yet"))
          Spacer()
          Button(refreshingKnownWords ? tr("Refreshing…") : tr("Refresh")) {
            refreshingKnownWords = true
            Task {
              await app.refreshKnownWords(force: true)
              refreshingKnownWords = false
            }
          }
          .disabled(refreshingKnownWords || app.setup.anki != nil)
        }
      }
    } header: {
      Text(tr("AI"))
    }
  }

  private var decksSection: some View {
    Section {
      if app.setup.anki != nil {
        Label(tr("Open Anki to choose decks."), systemImage: "exclamationmark.triangle")
          .foregroundStyle(.secondary)
      } else {
        let decks = AppSettings.leafDecks(app.deckStats)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
          GridRow {
            Text(tr("Deck")).gridColumnAlignment(.leading)
            Text(tr("Check duplicates"))
            Text(tr("Known words"))
          }
          .font(.caption).foregroundStyle(.secondary)
          ForEach(decks) { deck in
            GridRow {
              VStack(alignment: .leading, spacing: 1) {
                Text(DeckName.split(deck.name).name).lineLimit(1)
                Text(tr("%d of %d started", deck.started, deck.total)).font(.caption2)
                  .foregroundStyle(.secondary)
              }
              .help(deck.name)
              Toggle(tr("Check duplicates"), isOn: checkedBinding(deck.name)).labelsHidden()
                .disabled(deck.name == settings.deck)
              Picker(tr("Known words"), selection: knownModeBinding(deck.name)) {
                Text(tr("Not used")).tag(KnownWordMode.none)
                Text(tr("Started cards")).tag(KnownWordMode.started)
                Text(tr("All cards")).tag(KnownWordMode.all)
              }
              .labelsHidden()
              .frame(width: 140)
            }
          }
        }
        Button(tr("Reset to defaults")) {
          settings.checkedDecks = nil
          settings.knownWordModes = nil
          Task { await app.refreshKnownWords(force: true) }
        }
      }
    } header: {
      Text(tr("Decks"))
    } footer: {
      Text(
        tr(
          "A word already in a checked deck can't be added again; new cards count too. Known words feed the i+1 examples: “All cards” suits decks you know but haven't studied in Anki (for example JLPT N5)."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
    }
  }

  private var fieldsSection: some View {
    Section {
      ForEach(app.noteTypeFields.keys.sorted(), id: \.self) { noteType in
        let fields = app.noteTypeFields[noteType] ?? []
        let detected = WordFields.detectWord(in: fields) ?? ""
        Picker(noteType, selection: fieldBinding(noteType, detected: detected)) {
          ForEach(fields, id: \.self) { field in
            Text(field == detected ? tr("%@ (auto)", field) : field).tag(field)
          }
        }
      }
    } header: {
      Text(tr("Word field per note type"))
    } footer: {
      Text(tr("Which field holds the word, for the duplicate check and Known words."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  // MARK: Bindings that start from the computed defaults on first edit

  private func checkedBinding(_ deck: String) -> Binding<Bool> {
    Binding(
      get: { settings.resolvedCheckedDecks(app.deckStats).contains(deck) },
      set: { isOn in
        var decks = settings.resolvedCheckedDecks(app.deckStats)
        decks.removeAll { $0 == deck }
        if isOn { decks.append(deck) }
        settings.checkedDecks = decks
      })
  }

  private func knownModeBinding(_ deck: String) -> Binding<KnownWordMode> {
    Binding(
      get: { settings.resolvedKnownWordModes(app.deckStats)[deck] ?? .none },
      set: { mode in
        var modes = settings.resolvedKnownWordModes(app.deckStats)
        modes[deck] = mode == .none ? nil : mode
        settings.knownWordModes = modes
        if settings.aiEnabled { Task { await app.refreshKnownWords(force: true) } }
      })
  }

  private func fieldBinding(_ noteType: String, detected: String) -> Binding<String> {
    Binding(
      get: { settings.wordFieldOverrides[noteType] ?? detected },
      set: { field in
        settings.wordFieldOverrides[noteType] = field == detected ? nil : field
      })
  }
}

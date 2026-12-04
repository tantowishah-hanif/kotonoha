import AppKit
import Carbon.HIToolbox

/// End-to-end run through the real windows, started with `-E2EOutput <dir>` (see scripts/e2e.sh).
/// Writes results.json plus PNG snapshots of the app's own windows, then quits.
@MainActor
enum E2E {
  private struct Case {
    let name: String
    let text: String
  }

  private static let cases: [Case] = [
    Case(name: "empty", text: ""),
    Case(name: "sentence", text: "お客様のご要望を確認したうえで、対応方針を検討させていただきます。"),
    Case(name: "long-katakana", text: "ソフトウェアエンジニア"),
    Case(name: "phrase-with-name", text: "ノートラスで成長させたい能力"),
    Case(name: "phrase", text: "成長させたい能力"),
    Case(name: "colon-sentence", text: "日本語： 日本語でのコミュニケーションをさらに高め、チーム内での議論や意思決定にも積極的に参加できるようになる。"),
    Case(
      name: "long-sentence",
      text: "来週の定例会議までに、新しい機能のリリース計画と仕様をチーム全員で共有し、お客様からのご要望を確認したうえで対応方針を検討させていただきます。"),
    Case(name: "english", text: "approval"),
    Case(name: "too-long", text: String(repeating: "検討", count: 160)),  // over the 300-character extraction limit
    Case(name: "name", text: "佐藤"),
    Case(name: "unknown", text: "ノートラス"),
    Case(name: "inflected", text: "検討させていただきます"),
    Case(name: "humble", text: "伺いました"),
    Case(name: "homograph", text: "生物"),
    Case(name: "no-example", text: "稟議"),
    Case(name: "kana-only", text: "ありがとう"),
    Case(name: "katakana", text: "アサイン"),
    Case(name: "work-share", text: "共有"),
    Case(name: "work-confirm", text: "確認"),
    Case(name: "work-handle", text: "対応"),
    Case(name: "work-roger", text: "了解"),
    Case(name: "single-kanji", text: "野"),  // の, not inside 野球
    Case(name: "katakana-compound", text: "新しいテストサーバーの担当者を確認します"),  // テスト+サーバー, not in JMdict
    Case(
      name: "slack-emoji",
      text: ":warning:リマインド:warning:\n"
        + String(repeating: "お客様のご要望を確認しました。:pray::tada:\n", count: 9)),
  ]

  /// Rare words, so at least one isn't in the user's decks; the first not already in Anki is added.
  private static let addCandidates = ["敷衍", "嚆矢", "斟酌", "遷延", "瑕疵", "逓減"]

  static func run(app: AppDelegate, output: URL) {
    Task {
      try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
      var results: [String: Any] = [
        "aiEnabled": app.settings.aiEnabled, "deck": app.settings.deck,
        "explanationLanguage": app.settings.explanationLanguage.rawValue,
        "japaneseUI": L10n.isJapanese,
        "launchedAtLogin": LoginItem.launchedAtLogin,
      ]
      await app.state.checkSetup()
      results["setup"] = [
        "dictionary": app.state.setup.dictionary as Any, "claude": app.state.setup.claude as Any,
        "anki": app.state.setup.anki as Any, "knownWords": app.state.knownWordCount as Any,
      ]

      var caseResults: [[String: Any]] = []
      for item in cases {
        app.showPanel(text: item.text)
        // With AI on, while the call runs the example area shows progress, not a dictionary example.
        let started = front(app).model
        let whileRunning: [String: Any] = [
          "aiRunning": started.isAIRunning, "exampleWhileRunning": started.draft?.example.ja ?? "",
          "sourceWhileRunning": "\(started.exampleSource)",
        ]
        await settle(front(app).model)
        let file = "panel-\(item.name).png"
        snapshot(front(app).window, to: output.appending(path: file))
        caseResults.append(
          summary(front(app).model, name: item.name, text: item.text, snapshot: file)
            .merging(whileRunning) { current, _ in current })
      }
      results["cases"] = caseResults
      results["composing"] = await composingFlow(app, output: output)
      results["editShortcuts"] = await editShortcutsFlow(app)
      results["screenLookup"] = await screenLookupFlow(app, output: output)
      if app.settings.aiEnabled {
        results["askAI"] = await askAIFlow(app, output: output)
        results["entrySwitch"] = await entrySwitchFlow(app, output: output)
      }
      if app.state.setup.anki != nil {
        // Anki unreachable: only the lookups above make sense.
        let data = try? JSONSerialization.data(
          withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        try? data?.write(to: output.appending(path: "results.json"))
        NSApp.terminate(nil)
        return
      }
      results["sentenceTranslation"] = await sentenceTranslationFlow(app, output: output)
      results["extraction"] = await extractionFlow(app, output: output)
      results["history"] = await historyFlow(app, output: output)
      results["add"] = await addFlow(app, output: output)
      results["panels"] = await panelsFlow(app, output: output)
      results["hideTranslation"] = await hideTranslationFlow(app, output: output)
      results["deckChange"] = await deckChangeFlow(app)
      results["library"] = await libraryFlow(
        app, output: output, word: (results["add"] as? [String: Any])?["word"] as? String)

      app.openSettings()
      _ = await waitUntil(timeout: 10) {
        !app.state.deckStats.isEmpty || app.state.setup.anki != nil
      }
      try? await Task.sleep(for: .milliseconds(500))
      snapshot(app.settingsWindow, to: output.appending(path: "settings.png"))

      let data = try? JSONSerialization.data(
        withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
      try? data?.write(to: output.appending(path: "results.json"))
      NSApp.terminate(nil)
    }
  }

  /// Typing with the Japanese input method: the placeholder hides while the text is still marked.
  private static func composingFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    app.showPanel(text: "")
    await settle(front(app).model)
    let (window, model) = front(app)
    guard let textView = composingTextView(in: window.contentView) else {
      return ["error": "search box not found"]
    }
    var result: [String: Any] = ["placeholderBefore": model.showsPlaceholder]
    textView.setMarkedText(
      "ひどうき", selectedRange: NSRange(location: 4, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    try? await Task.sleep(for: .milliseconds(300))
    result["placeholderWhileComposing"] = model.showsPlaceholder
    result["textWhileComposing"] = model.copiedText
    snapshot(window, to: output.appending(path: "panel-composing.png"))
    textView.setMarkedText(
      "", selectedRange: NSRange(location: 0, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    try? await Task.sleep(for: .milliseconds(300))
    result["placeholderAfterCancel"] = model.showsPlaceholder

    // Composing over the selected copied word, then cancelling, must not bring the word back.
    app.showPanel(text: "検討")
    await settle(model)
    textView.selectAll(nil)
    textView.setMarkedText(
      "か", selectedRange: NSRange(location: 1, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    try? await Task.sleep(for: .milliseconds(300))
    result["textComposingOverWord"] = model.copiedText
    textView.setMarkedText(
      "", selectedRange: NSRange(location: 0, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    try? await Task.sleep(for: .milliseconds(300))
    result["boxAfterCancelOverWord"] = textView.string
    app.closeAllPanels()
    return result
  }

  /// ⌘A, ⌘C, ⌘Z and ⌘V in the search box, and ⌘Z after the Clear button, sent as key events so they take the user's route (window, then the
  /// main menu's Edit items). The user's clipboard is put back afterwards.
  private static func editShortcutsFlow(_ app: AppDelegate) async -> [String: Any] {
    let text = "会議を確認しました"
    app.showPanel(text: text)
    await settle(front(app).model)
    let (window, model) = front(app)
    guard let textView = composingTextView(in: window.contentView) else {
      return ["error": "search box not found"]
    }
    window.makeFirstResponder(textView)
    textView.setSelectedRange(NSRange(location: 0, length: 0))

    let pasteboard = NSPasteboard.general
    let saved = (pasteboard.pasteboardItems ?? []).map { item in
      let copy = NSPasteboardItem()
      for type in item.types {
        if let data = item.data(forType: type) { copy.setData(data, forType: type) }
      }
      return copy
    }
    pasteboard.clearContents()
    var ownChange = pasteboard.changeCount
    defer {
      // Unless something else was copied meanwhile, which must not be overwritten.
      if pasteboard.changeCount == ownChange {
        pasteboard.clearContents()
        pasteboard.writeObjects(saved)
      }
    }

    var result: [String: Any] = ["text": text]
    var activeThroughout = true
    func press(_ key: String, _ keyCode: Int, _ modifiers: NSEvent.ModifierFlags = []) async {
      // Key presses only reach the active app: if another app took focus mid-run, take it back first.
      if !NSApp.isActive || !window.isKeyWindow {
        // A plain activate() is only a request on macOS 14+; ask on behalf of the frontmost app instead.
        if let frontmost = NSWorkspace.shared.frontmostApplication {
          NSRunningApplication.current.activate(from: frontmost)
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        activeThroughout =
          await waitUntil(timeout: 5) { NSApp.isActive && window.isKeyWindow } && activeThroughout
      }
      for type in [NSEvent.EventType.keyDown, .keyUp] {
        guard
          let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
            keyCode: UInt16(keyCode))
        else { continue }
        NSApp.sendEvent(event)
      }
      try? await Task.sleep(for: .milliseconds(300))
    }
    await press("a", kVK_ANSI_A, .command)
    result["selectedAfterSelectAll"] = textView.selectedRange().length
    await press("c", kVK_ANSI_C, .command)
    ownChange = pasteboard.changeCount
    result["copied"] = pasteboard.string(forType: .string) ?? ""
    await press("\u{7F}", kVK_Delete)
    result["afterDelete"] = model.copiedText
    await press("z", kVK_ANSI_Z, .command)
    result["afterUndo"] = model.copiedText
    await press("a", kVK_ANSI_A, .command)
    await press("\u{7F}", kVK_Delete)
    await press("v", kVK_ANSI_V, .command)
    result["afterPaste"] = model.copiedText
    // Text the app replaces itself (the Clear button) leaves nothing stale for ⌘Z to undo.
    textView.insertText("会議", replacementRange: textView.selectedRange())
    model.clearSearch()
    try? await Task.sleep(for: .milliseconds(300))
    await press("z", kVK_ANSI_Z, .command)
    result["undoAfterClear"] = model.copiedText
    result["activeThroughout"] = activeThroughout
    app.closeAllPanels()
    return result
  }

  /// Screen lookup from the selected image onwards, plus the overlay drawn over a made-up frozen screen. Never
  /// captures the real screen: that would show the Screen Recording prompt.
  private static func screenLookupFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    func lookUp(_ image: CGImage?, name: String) async -> [String: Any] {
      app.closeAllPanels()
      guard let image else { return ["error": "image not rendered"] }
      let first = app.screenLookup.lookUp(in: image)
      let second = app.screenLookup.lookUp(in: image)
      await first?.value
      guard let (window, model) = app.frontPanel else { return ["error": "no panel opened"] }
      await settle(model)
      let file = "panel-screen-\(name).png"
      snapshot(window, to: output.appending(path: file))
      var result = summary(model, name: name, text: model.copiedText, snapshot: file)
      result["notice"] =
        model.notice.map { notice -> String in
          switch notice {
          case .screenRecordingPermission: "screenRecordingPermission"
          case .message(let message): message
          }
        } ?? NSNull()
      result["secondTriggerIgnored"] = first != nil && second == nil
      return result
    }

    var result: [String: Any] = [:]
    for (name, lines) in [
      ("word", ["会議"]), ("sentence", ["会議の資料を共有しました"]), ("blank", []),
    ] {
      result[name] = await lookUp(TextImage.render(lines), name: name)
    }
    // A tall, narrow selection without text: most likely vertical text, which Vision doesn't read.
    result["column"] = await lookUp(TextImage.render(["", ""], width: 60), name: "column")

    // A frozen "screen" left of the main display, with two lines of text; the selection covers the first line.
    guard
      let image = TextImage.render(["", "", "", "", "来週の定例会議", "会議の資料を共有しました"])
    else { return result }
    let scale: CGFloat = 2
    let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    let screen = FrozenScreen(
      image: image, frame: CGRect(origin: CGPoint(x: -size.width, y: 200), size: size),
      scale: scale)
    let view = SelectionView(image: image, frame: CGRect(origin: .zero, size: size))
    let selection = CGRect(x: 4, y: 52, width: 196, height: 40)
    view.selection = selection
    snapshot(view, to: output.appending(path: "screen-overlay.png"))
    result["overlay"] = await lookUp(
      SelectionOverlay.crop(
        screen, to: selection.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)),
      name: "overlay-crop")

    app.closeAllPanels()
    app.showPanel(text: "", notice: .screenRecordingPermission)
    if let (window, model) = app.frontPanel {
      await settle(model)
      snapshot(window, to: output.appending(path: "panel-screen-permission.png"))
      result["permissionNotice"] = model.notice == .screenRecordingPermission
    }
    app.closeAllPanels()
    return result
  }

  private static func composingTextView(in view: NSView?) -> ComposingTextView? {
    guard let view else { return nil }
    if let textView = view as? ComposingTextView { return textView }
    return view.subviews.lazy.compactMap { composingTextView(in: $0) }.first
  }

  /// Words missing from JMdict, explained only after the explicit "Ask AI" click.
  private static func askAIFlow(_ app: AppDelegate, output: URL) async -> [[String: Any]] {
    var results: [[String: Any]] = []
    for (name, text) in [("ask-name", "ノートラス"), ("ask-compound", "未学習")] {
      app.showPanel(text: text)
      await settle(front(app).model)
      let start = Date()
      front(app).model.askAIAnyway()
      await settle(front(app).model)
      var result = summary(front(app).model, name: name, text: text, snapshot: "panel-\(name).png")
      result["askSeconds"] = Date().timeIntervalSince(start)
      snapshot(front(app).window, to: output.appending(path: "panel-\(name).png"))
      results.append(result)
    }
    return results
  }

  /// Switching entries mid-call (生物: せいぶつ → なまもの → back): each call keeps running in the background,
  /// so the second entry's example is ready (or nearly) when it's picked again.
  private static func entrySwitchFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    let keptHistory = app.settings.keepHistory
    defer { app.settings.keepHistory = keptHistory }  // E2E shares the app's real defaults domain
    app.settings.keepHistory = false  // otherwise both come straight from History
    app.closeAllPanels()
    app.showPanel(text: "生物")
    let model = front(app).model
    guard case .found(_, let entries) = model.lookup, entries.count > 1,
      let first = model.selectedEntryID, let second = entries.first(where: { $0.id != first })?.id
    else { return ["lookup": "\(model.lookup)"] }
    model.select(entryID: second)
    try? await Task.sleep(for: .milliseconds(200))
    model.select(entryID: first)
    let firstStillRunning = model.isAIRunning
    await settle(model)
    let firstSource = "\(model.exampleSource)"
    let start = Date()
    model.select(entryID: second)
    // Ran in the background: on switching back, the second entry's call is already done, or still the one
    // started before the switch (a restart would show progress starting now).
    let secondContinued: Bool =
      if case .running(let since) = model.ai { since < start } else { model.exampleSource == .ai }
    await settle(model)
    snapshot(front(app).window, to: output.appending(path: "panel-entry-switch.png"))
    app.closeAllPanels()
    return [
      "firstStillRunning": firstStillRunning, "firstSource": firstSource,
      "secondSource": "\(model.exampleSource)",
      "secondContinued": secondContinued, "secondWaitSeconds": Date().timeIntervalSince(start),
    ]
  }

  private static func addFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    // A saved Checked-decks choice without Kotonoha's own deck (renamed, or chosen before it existed): the
    // duplicate check must still look there.
    let previousChecked = app.settings.checkedDecks
    app.settings.checkedDecks = (previousChecked ?? []).filter { $0 != app.settings.deck }
    defer { app.settings.checkedDecks = previousChecked }  // E2E shares the app's real defaults domain
    let deckTotal = { app.state.deckStats.first { $0.name == app.settings.deck }?.total ?? 0 }
    for word in addCandidates {
      app.showPanel(text: word)
      await settle(front(app).model)
      guard front(app).model.duplicate == .none, front(app).model.canAdd else { continue }
      let totalBefore = deckTotal()
      front(app).model.addToAnki()
      _ = await waitUntil(timeout: 10) {
        front(app).model.add != .adding && front(app).model.add != .idle
      }
      let added = front(app).model.add
      _ = await waitUntil(timeout: 5) { deckTotal() > totalBefore }
      let totalAfter = deckTotal()
      // Switching to another entry and back re-runs the duplicate check: it must stay blocked.
      let addedModel = front(app).model
      if let id = addedModel.selectedEntryID { addedModel.select(entryID: id) }
      await settle(addedModel)
      let duplicateAfterReselect = "\(addedModel.duplicate)"
      let canAddAfterReselect = addedModel.canAdd
      snapshot(front(app).window, to: output.appending(path: "add-done.png"))
      app.showPanel(text: word)
      await settle(front(app).model)
      snapshot(front(app).window, to: output.appending(path: "add-again.png"))
      return [
        "word": word, "result": "\(added)", "duplicateAfterwards": "\(front(app).model.duplicate)",
        "canAddAfterwards": front(app).model.canAdd,
        "duplicateAfterReselect": duplicateAfterReselect,
        "canAddAfterReselect": canAddAfterReselect,
        "deckCardsBefore": totalBefore, "deckCardsAfter": totalAfter,
      ]
    }
    return ["word": NSNull(), "result": "no candidate was free to add (setup: \(app.state.setup))"]
  }

  /// A sentence → its words (on this Mac) → open the selected words as panels, none saved to History.
  private static func extractionFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    app.closeAllPanels()
    app.showPanel(text: "新しい機能をリリースする前に、チームで仕様を共有しましょう。")
    let sentencePanel = front(app).model
    _ = await waitUntil(timeout: 10) { !sentencePanel.candidateStatus.values.contains(.checking) }
    try? await Task.sleep(for: .milliseconds(300))
    snapshot(front(app).window, to: output.appending(path: "extraction.png"))
    guard case .sentence(let candidates, _) = sentencePanel.lookup else {
      return ["lookup": "\(sentencePanel.lookup)"]
    }
    let historyBefore = app.state.history.entries.count
    // Word preview: the 2nd word, as ↓ in the focused list would show it.
    let firstPreviewed = sentencePanel.wordPreview?.candidate.word
    sentencePanel.moveHighlight(by: 1)
    try? await Task.sleep(for: .milliseconds(200))
    snapshot(front(app).window, to: output.appending(path: "word-preview.png"))
    let preview = sentencePanel.wordPreview
    let panelsBeforeOpening = app.panels.count
    // ↗ on the previewed word, then on the first one: each opens its own panel.
    let words = [preview?.candidate.word, candidates.first?.word].compactMap { $0 }
    for word in words { app.showPanel(text: word, origin: .extraction) }
    for panel in app.panels.dropFirst() { await settle(panel.model) }
    return [
      "candidates": candidates.map(\.word),
      "status": candidates.map {
        "\($0.word):\(sentencePanel.candidateStatus[$0.id] ?? .checking)"
      },
      "opened": words, "panels": app.panels.count,
      "openedOrigins": app.panels.dropFirst().map { "\($0.model.origin)" },
      "historyUnchanged": app.state.history.entries.count == historyBefore,
      "sentenceSentToAI": sentencePanel.ai != .idle,
      "previewFirst": firstPreviewed ?? NSNull(),
      "previewed": preview?.candidate.word ?? NSNull(),
      "previewMeanings": preview?.meanings.count ?? 0,
      "previewOpenedPanels": panelsBeforeOpening != 1,
      "extractMs": sentencePanel.metrics.lookup.map(ms) ?? NSNull(),
    ]
  }

  /// A sentence's on-device translation, with a canned translator so the layout is checked whether or not
  /// this Mac has Japanese → English downloaded (the cases above use the real one).
  private static func sentenceTranslationFlow(_ app: AppDelegate, output: URL) async -> [String:
    Any]
  {
    let real = app.state.translator
    let previousHide = app.settings.hideTranslation
    defer {
      app.state.translator = real
      app.settings.hideTranslation = previousHide
    }
    var result: [String: Any] = [:]
    let historyBefore = app.state.history.entries.count
    for (name, availability, hide) in [
      ("sentence-translated", TranslatorStatus.installed, false),
      ("sentence-translation-hidden", .installed, true),
      ("sentence-needs-download", .needsDownload, false),
    ] {
      app.closeAllPanels()
      app.settings.hideTranslation = hide
      app.state.translator = FixedTranslator(availability: availability)
      app.showPanel(text: "ノートラスで成長させたい能力")
      let model = front(app).model
      _ = await waitUntil(timeout: 5) {
        model.sentenceTranslation != .running && model.sentenceTranslation != .idle
      }
      await settle(model)
      snapshot(front(app).window, to: output.appending(path: "panel-\(name).png"))
      let summary: [String: Any] = [
        "translation": "\(model.sentenceTranslation)", "shown": model.showsTranslation,
        "ai": "\(model.ai)", "translationMs": model.metrics.translation.map(ms) ?? NSNull(),
      ]
      result[name] = summary
    }
    app.closeAllPanels()
    result["historyUnchanged"] = app.state.history.entries.count == historyBefore
    return result
  }

  /// A word looked up before reopens from History: instant, no Claude call (when its example came from AI).
  private static func historyFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    app.closeAllPanels()
    let word = "共有"  // looked up earlier in the run
    app.showPanel(text: word)
    let model = front(app).model
    await settle(model)
    snapshot(front(app).window, to: output.appending(path: "history-reopen.png"))
    app.openHistory()
    try? await Task.sleep(for: .milliseconds(600))
    snapshot(app.historyWindow, to: output.appending(path: "history.png"))
    app.historyWindow.close()
    return [
      "entries": app.state.history.entries.count,
      "words": app.state.history.entries.prefix(20).map(\.word),
      "fromHistory": model.fromHistory, "ai": "\(model.ai)",
      "lookupMs": model.metrics.lookup.map(ms) ?? NSNull(),
      "extractedWordsInHistory": app.state.history.entries.contains {
        ["機能", "仕様", "リリース"].contains($0.word)
      },
    ]
  }

  /// "Hide example translations": a button first, the translation after a click, hidden again for a new word.
  private static func hideTranslationFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    let previous = app.settings.hideTranslation
    defer { app.settings.hideTranslation = previous }  // E2E shares the app's real defaults domain
    app.closeAllPanels()
    app.settings.hideTranslation = true
    app.showPanel(text: "確認")
    await settle(front(app).model)
    let hiddenFirst = !front(app).model.showsTranslation
    snapshot(front(app).window, to: output.appending(path: "translation-hidden.png"))
    front(app).model.translationRevealed = true
    try? await Task.sleep(for: .milliseconds(300))
    let revealed = front(app).model.showsTranslation
    snapshot(front(app).window, to: output.appending(path: "translation-revealed.png"))
    app.showPanel(text: "対応")
    await settle(front(app).model)
    let hiddenForNext = !front(app).model.showsTranslation
    app.closeAllPanels()
    return [
      "hiddenFirst": hiddenFirst, "revealedAfterClick": revealed,
      "hiddenForNextWord": hiddenForNext,
    ]
  }

  /// Changing Kotonoha's deck in real Anki, on throwaway "Kotonoha E2E …" decks and separate settings (never the
  /// user's): only Kotonoha's cards move, other cards stay, a deck Kotonoha created is removed once empty.
  private static func deckChangeFlow(_ app: AppDelegate) async -> [String: Any] {
    let first = "Kotonoha E2E Deck"
    let group = "Kotonoha E2E Group"
    let moved = "\(group)::Moved"
    let other = "Kotonoha E2E Other"
    let suite = "kotonoha-e2e-deck-\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.deck = first
    let state = AppState(settings: settings, store: app.state.store, historyURL: nil)
    var result: [String: Any] = [:]
    do {
      let anki = state.anki
      _ = try await anki.ensureDeck(first)
      settings.createdDecks = [first]
      _ = try await anki.ensureDeck(group)
      _ = try await anki.ensureDeck(other)  // stands in for a deck the user made
      _ = try await anki.addNote(fields: ["Word": "E2E移動テスト", "Reading": "", "Meaning": "e2e"])
      func basic(_ deck: String) async throws {
        let note: [String: Any] = [
          "deckName": deck, "modelName": "Basic", "fields": ["Front": "e2e \(deck)", "Back": "x"],
          "options": ["allowDuplicate": true],
        ]
        _ = try await anki.invoke("addNote", ["note": note], as: Int.self)
      }
      try await basic(first)
      try await basic(other)

      let toMoved = try await state.changeDeck(to: moved)
      let firstInfo = try await anki.deckInfo(first)
      result["firstMove"] = [
        "moved": toMoved.moved, "removedOld": toMoved.removedOldDeck,
        "otherCardStayed": firstInfo.otherCards == 1 && firstInfo.ownCards == 0,
        "deckNow": settings.deck,
      ]
      let otherInfo = try await state.anki.deckInfo(other)
      let toOther = try await state.changeDeck(to: other)
      let names = try await anki.deckNames()
      let otherAfter = try await anki.deckInfo(other)
      result["secondMove"] = [
        "asksFirst": otherInfo.otherCards == 1, "moved": toOther.moved,
        "removedOld": toOther.removedOldDeck, "movedDeckGone": !names.contains(moved),
        "groupKept": names.contains(group),
        "otherDeckCards": "\(otherAfter.ownCards)+\(otherAfter.otherCards)",
        "otherDeckCreatedByKotonoha": settings.createdDeck(other),
      ]
    } catch {
      result["error"] = "\(error)"
    }
    return result
  }

  /// Several lookups → several cascaded panels; the same word focuses its panel; the count is capped.
  private static func panelsFlow(_ app: AppDelegate, output: URL) async -> [String: Any] {
    app.closeAllPanels()
    var result: [String: Any] = ["afterCloseAll": app.panels.count]
    for word in ["検討", "共有", "確認"] {
      app.showPanel(text: word)
      await settle(front(app).model)
    }
    result["afterThreeWords"] = app.panels.count
    let frames = app.panels.map(\.window.frame)
    result["cascaded"] = zip(frames, frames.dropFirst()).allSatisfy {
      $1.minX > $0.minX && $1.maxY < $0.maxY
    }
    result["earlierPanelKeepsItsWord"] = app.panels.first?.model.draft?.dictionaryForm == "検討"
    app.showPanel(text: "検討")
    result["sameWordFocusesExisting"] = app.panels.count == 3 && front(app).model.copiedText == "検討"
    for word in ["対応", "了解", "伺う", "稟議"] {
      app.showPanel(text: word)
      await settle(front(app).model)
    }
    result["cappedCount"] = app.panels.count
    snapshot(front(app).window, to: output.appending(path: "panels-front.png"))
    app.closeAllPanels()
    result["closedAll"] = app.panels.isEmpty
    return result
  }

  private static func libraryFlow(_ app: AppDelegate, output: URL, word: String?) async -> [String:
    Any]
  {
    let library = app.libraryModel
    app.openLibrary()
    _ = await waitUntil(timeout: 10) { library.state != .loading }
    try? await Task.sleep(for: .milliseconds(500))
    snapshot(app.libraryWindow, to: output.appending(path: "library.png"))
    var result: [String: Any] = ["state": "\(library.state)", "count": library.notes.count]
    guard let word,
      let note = library.notes.first(where: { AnkiNote.plainText($0.field("Word")) == word })
    else { return result }

    library.select(note.id)
    library.search = word
    library.draft.meaning += " (edited by E2E)"
    library.draft.enToJp = true
    await library.save()
    let saved = library.notes.first { $0.id == note.id }
    result["saveMessage"] = library.message ?? ""
    result["savedMeaning"] = saved.map { AnkiNote.plainText($0.field("Meaning")) } ?? ""
    result["savedCards"] = saved?.cardCount ?? 0
    try? await Task.sleep(for: .milliseconds(400))
    snapshot(app.libraryWindow, to: output.appending(path: "library-edited.png"))

    await library.delete()
    library.search = ""
    await library.load()
    result["deleted"] = !library.notes.contains { $0.id == note.id }
    return result
  }

  // MARK: Helpers

  static func ms(_ duration: Duration) -> Double {
    Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
  }

  private static func front(_ app: AppDelegate) -> (window: KotonohaPanel, model: PanelModel) {
    app.frontPanel!
  }

  /// Waits until the lookup, duplicate check and AI call have all finished.
  private static func settle(_ model: PanelModel) async {
    _ = await waitUntil(timeout: 45) {
      if model.duplicate == .checking { return false }
      if case .running = model.ai { return false }
      return true
    }
    try? await Task.sleep(for: .milliseconds(300))  // let SwiftUI lay out before the snapshot
  }

  private static func waitUntil(timeout: Double, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date.now.addingTimeInterval(timeout)
    while Date.now < deadline {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
  }

  private static func summary(_ model: PanelModel, name: String, text: String, snapshot: String)
    -> [String: Any]
  {
    func ms(_ duration: Duration?) -> Any {
      duration.map {
        Double($0.components.seconds) * 1000 + Double($0.components.attoseconds) / 1e15
      } ?? NSNull()
    }
    var result: [String: Any] = [
      "name": name, "text": text,
      "lookup": "\(model.lookup)".components(separatedBy: "(").first ?? "",
      "exampleSource": "\(model.exampleSource)",
      "ai": "\(model.ai)".components(separatedBy: "(").first ?? "",
      "aiMessage": { if case .failed(let m) = model.ai { return m } else { return "" } }(),
      "duplicate": "\(model.duplicate)", "canAdd": model.canAdd, "snapshot": snapshot,
      "lookupMs": ms(model.metrics.lookup), "duplicateMs": ms(model.metrics.duplicateCheck),
      "aiExampleMs": ms(model.metrics.aiExample), "aiDoneMs": ms(model.metrics.aiDone),
    ]
    if case .found(_, let entries) = model.lookup { result["entries"] = entries.count }
    if case .sentence(let candidates, _) = model.lookup {
      result["candidates"] = candidates.map(\.word)
      result["unknownWords"] = candidates.filter { !$0.inDictionary }.map(\.word)
      result["shownText"] = model.copiedText
      result["translation"] = "\(model.sentenceTranslation)"
    }
    result["fromHistory"] = model.fromHistory
    result["canAskAI"] = model.canAskAI
    if case .blocked(let message) = model.lookup { result["message"] = message }
    if let draft = model.draft {
      result["word"] = draft.dictionaryForm
      result["reading"] = draft.reading
      result["meaning"] = draft.meaningEn
      result["formality"] = draft.formalityLevel.rawValue
      result["exampleJa"] = draft.example.ja
      result["wholeWord"] = BoldExample.isWholeWord(draft.example.ja)
      result["exampleEn"] = draft.example.en
      result["translationShown"] =
        !model.hidesExampleTranslation && !draft.example.en.isEmpty && model.showsTranslation
      result["hint"] = draft.hint
    }
    return result
  }

  /// Draws a window's own content to PNG (no Screen Recording permission needed for one's own windows).
  static func snapshot(_ window: NSWindow, to url: URL) {
    guard let view = window.contentView?.superview ?? window.contentView else { return }
    snapshot(view, to: url)
  }

  static func snapshot(_ view: NSView, to url: URL) {
    view.layoutSubtreeIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: url)
  }
}

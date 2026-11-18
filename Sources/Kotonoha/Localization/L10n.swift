import Foundation

/// Language of the app's own interface (feature: app language setting).
enum AppLanguage: String, CaseIterable, Sendable {
  case system
  case english
  case japanese
}

/// Interface strings. English is the key; Japanese comes from `ja`. Views call `tr(...)` inside `body`, and
/// because it reads the observable setting, changing the language re-renders open windows immediately.
@MainActor
enum L10n {
  static var settings: AppSettings?

  static var isJapanese: Bool { isJapanese(settings?.appLanguage ?? .system) }

  static func isJapanese(_ language: AppLanguage) -> Bool {
    switch language {
    case .japanese: true
    case .english: false
    case .system: Locale.preferredLanguages.first?.hasPrefix("ja") == true
    }
  }

  static let ja: [String: String] = [
    "%@ (auto)": "%@（自動）",
    "%@ known words from your decks": "デッキから %@ 語の既習語",
    "%d of %d started": "%d / %d 枚 学習開始済み",
    "%d word(s) in History": "履歴に %d 語",
    "A word already in a checked deck can't be added again; new cards count too. Known words feed the i+1 examples: “All cards” suits decks you know but haven't studied in Anki (for example JLPT N5).":
      "チェック対象のデッキにある語は追加できません（新規カードも含む）。既習語は i+1 例文に使われます。「すべてのカード」は、Anki では学習していないが知っているデッキ（例：JLPT N5）向けです。",
    "AI off · everything stays on this Mac": "AI オフ・すべてこの Mac 内で完結",
    "AI on · only the word and its dictionary entry are sent": "AI オン・送信するのは単語と辞書項目のみ",
    "AI": "AI",
    "About": "情報",
    "Add to Anki": "Anki に追加",
    "Added 「%@」 (%d card(s)).": "「%@」を追加しました（%d 枚）。",
    "Added": "追加日",
    "Adding…": "追加中…",
    "All cards": "すべてのカード",
    "Already in %@": "%@ に追加済み",
    "Anki isn't running, or AnkiConnect isn't installed (add-on 2055492159).":
      "Anki が起動していないか、AnkiConnect がインストールされていません（アドオン 2055492159）。",
    "App language": "アプリの言語",
    "Ask AI": "AI に聞く",
    "Can't reach Anki": "Anki に接続できません",
    "Card": "カード",
    "Cards": "カード数",
    "Check duplicates": "重複チェック",
    "Checking AI…": "AI を確認中…",
    "Checking Anki…": "Anki を確認中…",
    "AI is ready.": "AI を使用できます。",
    "Claude Code isn't logged in. Run `claude` in Terminal and log in.":
      "Claude Code にログインしていません。ターミナルで `claude` を実行してログインしてください。",
    "Claude Code not found. Install it and run `claude` once to log in, or turn AI off.":
      "Claude Code が見つかりません。インストールして `claude` を一度実行してログインするか、AI をオフにしてください。",
    "AI unavailable.": "AI を使用できません。",
    "Clear All": "すべて消去",
    "Clear All…": "すべて消去…",
    "Clear History": "履歴を消去",
    "Clear all History?": "履歴をすべて消去しますか？",
    "Clear": "クリア",
    "Close All Panels": "すべてのパネルを閉じる",
    "Copy": "コピー",
    "Copy a Japanese word or sentence, then press": "日本語の単語か文をコピーして、",
    "Couldn't check Anki for duplicates.": "Anki の重複を確認できませんでした。",
    "Cut": "カット",
    "Deck": "デッキ",
    "Decks": "デッキ",
    "Delete 「%@」 and its %d card(s)?": "「%@」とそのカード %d 枚を削除しますか？",
    "Delete": "削除",
    "Dictionary unavailable.": "辞書を使用できません。",
    "Dictionary: JMdict and JMnedict © EDRDG (CC BY-SA 4.0). Example sentences: Tatoeba (CC BY 2.0 FR).":
      "辞書：JMdict・JMnedict © EDRDG（CC BY-SA 4.0）。例文：Tatoeba（CC BY 2.0 FR）。",
    "Directions": "カードの向き",
    "Drag over the text to look up · Esc to cancel": "調べる文字をドラッグで囲む・Esc でキャンセル",
    "EN→JP card": "英→日カード",
    "EN→JP hint": "英→日ヒント",
    "EN→JP hint: %@": "英→日ヒント：%@",
    "EXAMPLE": "例文",
    "Edit": "編集",
    "English": "英語",
    "Entry": "項目",
    "Example": "例文",
    "Explanation language": "説明の言語",
    "Translating on this Mac…": "この Mac で翻訳中…",
    "Waiting for Japanese and English to finish downloading…": "日本語と英語のダウンロード完了を待っています…",
    "To translate on this Mac, download Japanese and English once in System Settings → Language & Region → Translation Languages.":
      "この Mac で翻訳するには、システム設定 → 言語と地域 → 翻訳言語 で日本語と英語を一度ダウンロードしてください。",
    "Open System Settings": "システム設定を開く",
    "Open at login": "ログイン時に開く",
    "Only the installed app can open at login.": "ログイン時に開けるのはインストールしたアプリだけです。",
    "Kotonoha deck": "Kotonoha のデッキ",
    "New cards go to": "新しいカードの追加先",
    "Group": "グループ",
    "Top level": "最上位",
    "Deck name": "デッキ名",
    "Move to: %@": "移動先：%@",
    "Move": "移動",
    "Open Anki to change the deck.": "デッキを変更するには Anki を開いてください。",
    "Moving takes Kotonoha's own cards (with their review history) to the new deck. Other cards and decks are never changed. The old deck is removed only if Kotonoha created it and it's left empty.":
      "移動すると Kotonoha のカードだけが（学習履歴ごと）新しいデッキへ移ります。他のカードやデッキは一切変更しません。元のデッキは、Kotonoha が作成したもので空になった場合のみ削除します。",
    "Use “%@”?": "「%@」を使いますか？",
    "Move Kotonoha's cards there": "Kotonoha のカードを移動",
    "Cancel": "キャンセル",
    "This deck already has %d other cards. Kotonoha only adds its own cards and won't change the others.":
      "このデッキには他のカードが %d 枚あります。Kotonoha は自分のカードを追加するだけで、他のカードは変更しません。",
    "Couldn't reach Anki. Nothing was changed.": "Anki に接続できませんでした。何も変更していません。",
    "Moved %d card(s) to %@.": "%d 枚のカードを %@ に移動しました。",
    "Removed the empty deck %@.": "空になったデッキ %@ を削除しました。",
    "Kept %@ (it isn't empty, has subdecks, or wasn't created by Kotonoha).":
      "%@ は残しました（空でない・サブデッキがある・Kotonoha が作成したものでない、のいずれか）。",
    "Couldn't move the cards: %@": "カードを移動できませんでした：%@",
    "Enter a deck name.": "デッキ名を入力してください。",
    "Pick the group above instead of typing “::”.": "「::」を入力せず、上のグループから選んでください。",
    "Deck names can't contain quotation marks.": "デッキ名に引用符は使えません。",
    "Turned off in System Settings → Login Items.": "システム設定 → ログイン項目 でオフになっています。",
    "Open Login Items Settings": "ログイン項目の設定を開く",
    "Download Languages…": "言語をダウンロード…",
    "Translation isn't available on this Mac.": "この Mac では翻訳を利用できません。",
    "Couldn't translate on this Mac.": "この Mac で翻訳できませんでした。",
    "From history": "履歴から",
    "General": "一般",
    "History is off": "履歴はオフです",
    "History": "履歴",
    "History…": "履歴…",
    "In %@": "%@ にあり",
    "JP→EN card": "日→英カード",
    "Japanese (日本語で説明)": "日本語（日本語で説明）",
    "Japanese: definitions from Japanese Wiktionary on this Mac, examples without translation. With AI on, AI writes a definition only for words it doesn't have.":
      "日本語：定義はこの Mac 上の日本語版ウィクショナリーから、例文は訳なしで表示します。AI オンのときは、定義がない語だけ AI が定義を書きます。",
    "Japanese word or sentence": "日本語の単語または文",
    "Keep exactly one <b>…</b> around the word in the example.":
      "例文では単語を <b>…</b> でちょうど 1 か所だけ囲んでください。",
    "Keep history": "履歴を残す",
    "Known words not loaded yet": "既習語はまだ読み込まれていません",
    "Known words": "既習語",
    "Known": "既習",
    "Kotonoha History": "Kotonoha 履歴",
    "Kotonoha Library": "Kotonoha ライブラリ",
    "Kotonoha Settings": "Kotonoha 設定",
    "Library": "ライブラリ",
    "Library…": "ライブラリ…",
    "Meaning": "意味",
    "New": "新出",
    "Not in dictionary": "辞書にない",
    "Not in the dictionary": "辞書にありません",
    "Ask AI for a new example": "AI に新しい例文を依頼",
    "English meaning: no Japanese definition for this word.": "英語の意味です（この語には日本語の定義がありません）。",
    "Japanese definitions aren't installed. Run scripts/install.sh --update-dictionary.":
      "日本語の定義がインストールされていません。scripts/install.sh --update-dictionary を実行してください。",
    "Open in panel": "パネルで開く",
    "Also read %@ — open to choose": "%@ とも読みます — 開いて選んでください",
    "No dictionary words found in this sentence.": "この文に辞書の語は見つかりませんでした。",
    "No example in the dictionary for this word.": "この語の例文は辞書にありません。",
    "No history yet": "履歴はまだありません",
    "No words yet": "まだ単語がありません",
    "Not a word: %@": "単語ではありません：%@",
    "Not used": "使わない",
    "Open Anki to choose decks.": "デッキを選ぶには Anki を開いてください。",
    "Open Kotonoha  (⌥Space)": "Kotonoha を開く  (⌥Space)",
    "Look Up from Screen  (⌥⇧Space)": "画面から調べる  (⌥⇧Space)",
    "Open Kotonoha from the dictionary icon in the menu bar instead.":
      "代わりにメニューバーの辞書アイコンから開いてください。",
    "Open in Anki": "Anki で開く",
    "Open in Panel": "パネルで開く",
    "AI explains it from scratch (~10 s).": "AI が一から説明します（約 10 秒）。",
    "Quit Kotonoha": "Kotonoha を終了",
    "Paste": "ペースト",
    "Redo": "やり直す",
    "Refresh": "更新",
    "Refreshing…": "更新中…",
    "Regenerate": "再生成",
    "Reload from Anki (⌘R)": "Anki から再読み込み（⌘R）",
    "Reload": "再読み込み",
    "Reset to defaults": "初期設定に戻す",
    "Review history is lost. This can't be undone.": "学習履歴は失われ、元に戻せません。",
    "Same word with another reading in Anki: %@": "別の読みの同じ語が Anki にあります：%@",
    "Save": "保存",
    "Saved.": "保存しました。",
    "Select All": "すべてを選択",
    "Select a word": "単語を選択してください",
    "Settings": "設定",
    "Settings…": "設定…",
    "Showing the dictionary example.": "辞書の例文を表示しています。",
    "Started cards": "学習開始済みのカード",
    "System": "システム",
    "Ticking adds that card. Remove a card in Anki (Browse → delete, then Tools → Empty Cards).":
      "チェックするとそのカードを追加します。カードの削除は Anki で行ってください（ブラウズ → 削除、ツール → 空のカード）。",
    "Translation": "訳",
    "Turn on AI in Settings to ask about words that aren't in the dictionary.":
      "辞書にない語を AI に聞くには、設定で AI をオンにしてください。",
    "Turn on “Keep history” in Settings.": "設定で「履歴を残す」をオンにしてください。",
    "Undo": "取り消す",
    "Use AI for i+1 examples": "i+1 例文に AI を使う",
    "Which field holds the word, for the duplicate check and Known words.":
      "重複チェックと既習語に使う、単語が入っているフィールド。",
    "Word field per note type": "ノートタイプごとの単語フィールド",
    "Word, reading or meaning": "単語・読み・意味",
    "Words in this sentence": "この文の単語",
    "Words you add with ⌥Space appear here.": "⌥Space で追加した単語がここに表示されます。",
    "Words you look up (never sentences) are kept on this Mac, so reopening one is instant and needs no AI call. Words opened from an extracted sentence aren't kept.":
      "調べた単語（文は含みません）をこの Mac に保存するので、再表示がすぐで AI への問い合わせも不要です。文から抽出して開いた単語は保存されません。",
    "Words you look up appear here.": "調べた単語がここに表示されます。",
    "Your Anki cards aren't affected.": "Anki のカードには影響しません。",
    "⌥Space is already used by another app, so Kotonoha's hotkey is off.":
      "⌥Space は他のアプリで使用中のため、Kotonoha のショートカットはオフです。",
    "⌥⇧Space is already used by another app, so the Screen lookup hotkey is off.":
      "⌥⇧Space は他のアプリで使用中のため、画面から調べるショートカットはオフです。",
    "Use Look Up from Screen in the dictionary icon's menu in the menu bar instead.":
      "代わりにメニューバーの辞書アイコンのメニューから「画面から調べる」を使ってください。",
    "「%@」 is a name (%@), so it isn't explained.": "「%@」は人名・固有名（%@）のため説明しません。",
    "「%@」 isn't in the dictionary.": "「%@」は辞書にありません。",
    "Anki not running (or AnkiConnect not installed).": "Anki が起動していません（または AnkiConnect 未インストール）。",
    "AI took too long. Try again.": "AI の応答に時間がかかりすぎました。もう一度お試しください。",
    "AI returned an unexpected answer. Try again.": "AI から想定外の回答がありました。もう一度お試しください。",
    "The AI example didn't mark the word. Try again.": "AI の例文で単語が示されていませんでした。もう一度お試しください。",
    "Copy a word first.": "先に単語をコピーしてください。",
    "Couldn't find the screen under the pointer.": "ポインタの下にある画面が見つかりませんでした。",
    "Screen lookup needs the Screen Recording permission. Turn on Kotonoha under Screen Recording in System Settings → Privacy & Security, then reopen Kotonoha.":
      "画面から調べるには画面収録の許可が必要です。システム設定 → プライバシーとセキュリティ の「画面収録」で Kotonoha をオンにしてから、Kotonoha を開き直してください。",
    "No text found in the selection.": "選択した範囲に文字が見つかりませんでした。",
    "No horizontal text found. Vertical text can't be read.": "横書きの文字が見つかりませんでした。縦書きは読み取れません。",
    "Japanese words only.": "日本語の単語のみ対応しています。",
    "Unexpected reply from AnkiConnect.": "AnkiConnect から想定外の応答がありました。",
    "Words only — edit down to the word.": "単語のみ — 単語だけに編集してください。",
    "Too long to list its words (over 300 characters). Copy a shorter part.":
      "長すぎて単語を一覧にできません（300 文字まで）。短い部分をコピーしてください。",
    "Dictionary not installed. Run scripts/install.sh (or scripts/build-dictionary.py).":
      "辞書がインストールされていません。scripts/install.sh（または scripts/build-dictionary.py）を実行してください。",
    "AI is writing an example… %@s": "AI が例文を作成中… %@秒",
    "Looked up %d time(s), last %@": "%d 回調べました（最終：%@）",
    "AI writes an example using only words you already know, plus a hint for EN→JP cards. Only the word and its dictionary entry are sent. Off: everything stays on this Mac.":
      "AI が既に知っている単語だけで例文を作り、英→日カード用のヒントも書きます。送るのは単語と辞書項目のみです。オフの場合、すべてこの Mac 内で完結します。",
    "JP→EN": "日→英",
    "EN→JP": "英→日",
    "Show translation": "訳を表示",
    "Hide example translations": "例文の訳を隠す",
    "Try reading the example first; click “Show translation” (⌘T) to see it.":
      "まず例文を読んでみて、「訳を表示」（⌘T）で確認できます。",
    "Ask AI about 「%@」": "「%@」について AI に聞く",
    "Casual": "カジュアル",
    "Neutral": "中立",
    "Polite": "丁寧",
    "Humble": "謙譲",
    "Respectful": "尊敬",
  ]
}

/// Translates an interface string; `%@` / `%d` placeholders are filled from `args`.
@MainActor
func tr(_ key: String, _ args: any CVarArg...) -> String {
  L10n.translate(key, japanese: L10n.isJapanese, args)
}

extension L10n {
  static func translate(_ key: String, japanese: Bool, _ args: [any CVarArg] = []) -> String {
    let template = japanese ? (ja[key] ?? key) : key
    return args.isEmpty ? template : String(format: template, arguments: args)
  }
}

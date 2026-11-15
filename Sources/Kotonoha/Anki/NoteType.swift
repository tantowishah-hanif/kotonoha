import Foundation

/// The Anki note type Kotonoha creates. Templates and CSS must match docs/card-design/preview.html (a test checks).
enum NoteType {
  static let name = "Kotoba (JP⇄EN)"
  static let deck = "Japanese::Kotonoha"
  /// The default deck before the rename; its Kotonoha cards move to `deck` once (AppState.moveLegacyDeck).
  static let legacyDeck = "Japanese::Kotoba"
  static let tag = "kotobabar"

  static let fields = [
    "Word", "Reading", "Meaning", "Hint", "Usage", "Scenarios", "FormalityLevel", "FormalityNote",
    "Example",
    "ExampleEN", "JPEN", "ENJP",
  ]

  struct CardTemplate: Equatable {
    let name: String
    let front: String
    let back: String
  }

  static let templates = [
    CardTemplate(name: "JP→EN", front: jpenFront, back: jpenBack),
    CardTemplate(name: "EN→JP", front: enjpFront, back: enjpBack),
  ]

  static let jpenFront = #"""
    {{#JPEN}}<div class="kb"><div class="word front-only">{{Word}}</div></div>{{/JPEN}}
    """#

  static let jpenBack = #"""
    <div class="kb">
      <div class="word">{{Word}}</div>
      <div class="reading">{{Reading}}</div>
      {{#FormalityLevel}}<span class="badge" data-level="{{FormalityLevel}}">{{FormalityLevel}}</span>{{/FormalityLevel}}
      <hr id="answer">
      <div class="meaning">{{Meaning}}</div>
      {{#Example}}<div class="example">{{Example}}</div>{{/Example}}
      {{#ExampleEN}}<details class="reveal"><summary>Show translation</summary><div class="example-en">{{ExampleEN}}</div></details>{{/ExampleEN}}
    </div>
    """#

  static let enjpFront = #"""
    {{#ENJP}}<div class="kb prompt">
      <div class="meaning">{{Meaning}}</div>
      {{#Hint}}<div class="hint">{{Hint}}</div>{{/Hint}}
    </div>{{/ENJP}}
    """#

  static let enjpBack = #"""
    <div class="kb">
      <div class="prompt-small"><div class="meaning">{{Meaning}}</div>{{#Hint}}<div class="hint">{{Hint}}</div>{{/Hint}}</div>
      <hr id="answer">
      <div class="word">{{Word}}</div>
      <div class="reading">{{Reading}}</div>
      {{#FormalityLevel}}<span class="badge" data-level="{{FormalityLevel}}">{{FormalityLevel}}</span>{{/FormalityLevel}}
      {{#Example}}<div class="example">{{Example}}</div>{{/Example}}
      {{#ExampleEN}}<details class="reveal"><summary>Show translation</summary><div class="example-en">{{ExampleEN}}</div></details>{{/ExampleEN}}
    </div>
    """#

  static let css = #"""
    .card {
      --bg: #fafaf8;
      --fg: #1d1d1f;
      --muted: #6e6e73;
      --line: #e3e3e0;
      --accent: #c2410c;
      margin: 0;
      padding: 24px 20px 40px;
      background: var(--bg);
      color: var(--fg);
      font-family: "Hiragino Sans", "Hiragino Kaku Gothic ProN", "Noto Sans CJK JP", "Noto Sans JP", sans-serif;
      font-size: 18px;
      line-height: 1.6;
      text-align: center;
    }
    .card.nightMode, .card.night_mode {
      --bg: #1c1c1e;
      --fg: #f2f2f7;
      --muted: #a1a1a6;
      --line: #3a3a3c;
      --accent: #fb923c;
    }
    .kb { max-width: 520px; margin: 0 auto; }
    .word { font-size: 48px; font-weight: 600; letter-spacing: 0.04em; line-height: 1.3; margin-top: 12px; }
    .front-only { margin-top: 30vh; }
    .reading { font-size: 20px; color: var(--muted); margin-top: 4px; }
    hr#answer { border: none; border-top: 1px solid var(--line); margin: 20px 0; }
    .meaning { font-size: 22px; font-weight: 500; }
    .prompt .meaning { font-size: 28px; margin-top: 30vh; }
    .prompt-small .meaning { font-size: 16px; color: var(--muted); font-weight: 400; }
    .hint { font-size: 16px; color: var(--muted); margin-top: 6px; }
    .badge {
      display: inline-block;
      margin-top: 10px;
      padding: 2px 12px;
      border-radius: 999px;
      font-size: 13px;
      font-weight: 600;
      letter-spacing: 0.02em;
      border: 1px solid currentColor;
    }
    .badge[data-level="Casual"], .badge[data-level="カジュアル"] { color: #15803d; }
    .badge[data-level="Neutral"], .badge[data-level="中立"] { color: #57534e; }
    .badge[data-level="Polite"], .badge[data-level="丁寧"] { color: #1d4ed8; }
    .badge[data-level="Humble"], .badge[data-level="謙譲"] { color: #7e22ce; }
    .badge[data-level="Respectful"], .badge[data-level="尊敬"] { color: #be123c; }
    .nightMode .badge[data-level="Casual"], .nightMode .badge[data-level="カジュアル"], .night_mode .badge[data-level="Casual"], .night_mode .badge[data-level="カジュアル"] { color: #4ade80; }
    .nightMode .badge[data-level="Neutral"], .nightMode .badge[data-level="中立"], .night_mode .badge[data-level="Neutral"], .night_mode .badge[data-level="中立"] { color: #d6d3d1; }
    .nightMode .badge[data-level="Polite"], .nightMode .badge[data-level="丁寧"], .night_mode .badge[data-level="Polite"], .night_mode .badge[data-level="丁寧"] { color: #93c5fd; }
    .nightMode .badge[data-level="Humble"], .nightMode .badge[data-level="謙譲"], .night_mode .badge[data-level="Humble"], .night_mode .badge[data-level="謙譲"] { color: #d8b4fe; }
    .nightMode .badge[data-level="Respectful"], .nightMode .badge[data-level="尊敬"], .night_mode .badge[data-level="Respectful"], .night_mode .badge[data-level="尊敬"] { color: #fda4af; }
    .badge[data-level="Humble"]::after     { content: " 謙譲"; }
    .badge[data-level="Respectful"]::after { content: " 尊敬"; }
    .example { margin-top: 24px; font-size: 20px; text-align: left; }
    .example b { color: var(--accent); font-weight: 700; }
    details.reveal { margin-top: 14px; text-align: left; }
    details.reveal > summary {
      cursor: pointer;
      list-style: none;
      color: var(--muted);
      font-size: 15px;
      padding: 8px 0;
      -webkit-tap-highlight-color: transparent;
    }
    details.reveal > summary::-webkit-details-marker { display: none; }
    details.reveal > summary::before { content: "▸ "; }
    details.reveal[open] > summary::before { content: "▾ "; }
    .example-en { font-size: 16px; color: var(--muted); }
    """#
}

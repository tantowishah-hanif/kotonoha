import Foundation
import Testing

@testable import Kotonoha

@Suite struct AnkiNoteTests {
  private let explanation = Explanation(
    isWord: true, reason: "", dictionaryForm: "承知する", reading: "しょうちする",
    meaningEn: "to understand <formally>", hint: "to a superior", usage: "承知しました",
    scenarios: ["Replying to a client", "Slack & email"],
    example: .init(ja: "ご依頼の件、<b>承知しました</b>。<script>", en: "Understood."),
    formalityLevel: .humble, formalityNote: "Use instead of 了解しました.")

  @Test func mapsAndEscapesFields() {
    let fields = AnkiNote.fields(for: explanation, directions: .init(jpToEn: true, enToJp: false))
    #expect(Set(fields.keys) == Set(NoteType.fields))
    #expect(fields["Word"] == "承知する")
    #expect(fields["Meaning"] == "to understand &lt;formally&gt;")
    #expect(
      fields["Scenarios"] == "<ul><li>Replying to a client</li><li>Slack &amp; email</li></ul>")
    #expect(fields["Example"] == "ご依頼の件、<b>承知しました</b>。&lt;script&gt;")
    #expect(fields["FormalityLevel"] == "Humble")
    #expect(fields["JPEN"] == "y")
    #expect(fields["ENJP"] == "")
  }
}

@Suite struct AnkiClientTests {
  @Test func decodesResult() throws {
    let data = Data(#"{"result": 6, "error": null}"#.utf8)
    #expect(try AnkiClient.decode(data, as: Int.self) == 6)
  }

  @Test func surfacesAnkiError() {
    let data = Data(#"{"result": null, "error": "model was not found"}"#.utf8)
    #expect(throws: AnkiClient.Failure.anki("model was not found")) {
      try AnkiClient.decode(data, as: Int.self)
    }
  }

  @Test func escapesSearchSpecials() {
    #expect(AnkiClient.escapeSearch(#"a"b*c_d:e\f"#) == #"a\"b\*c\_d\:e\\f"#)
  }
}

@Suite struct NoteTypeTests {
  /// docs/card-design/preview.html is where the card design is tried out; NoteType must ship the same thing.
  @Test func matchesCardPreview() throws {
    let previewURL = URL(filePath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "docs/card-design/preview.html")
    let html = try String(contentsOf: previewURL, encoding: .utf8)

    func block(_ pattern: String) throws -> String {
      let regex = try NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators)
      let match = try #require(
        regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)))
      return String(html[try #require(Range(match.range(at: 1), in: html))]).trimmingCharacters(
        in: .whitespacesAndNewlines)
    }
    func template(_ id: String) throws -> String {
      try block(#"<script type="text/template" id="\#(id)">(.*?)</script>"#)
    }

    #expect(try template("jpen-front") == NoteType.jpenFront)
    #expect(try template("jpen-back") == NoteType.jpenBack)
    #expect(try template("enjp-front") == NoteType.enjpFront)
    #expect(try template("enjp-back") == NoteType.enjpBack)
    #expect(try block(#"<style id="card-css">(.*?)</style>"#) == NoteType.css)
  }
}

import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct LocalizationTests {
  @Test func translatesAndFormats() {
    #expect(L10n.translate("Add to Anki", japanese: true) == "Anki に追加")
    #expect(L10n.translate("Already in %@", japanese: true, ["ログラス"]) == "ログラス に追加済み")
    #expect(L10n.translate("Open %d", japanese: true, [3]) == "3 語を開く")
    #expect(L10n.translate("Add to Anki", japanese: false) == "Add to Anki")
    #expect(L10n.translate("Open %d", japanese: false, [3]) == "Open 3")
    #expect(L10n.isJapanese(.japanese) && !L10n.isJapanese(.english))
  }

  /// Every `tr("…")` string in the app has a Japanese translation, so no English slips into the Japanese UI.
  @Test func everyInterfaceStringIsTranslated() throws {
    let sources = repositoryRoot().appending(path: "Sources/Kotonoha")
    let regex = try NSRegularExpression(pattern: #"tr\(\s*"((?:[^"\\]|\\.)*)""#)
    let files = try #require(
      FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
    )
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    #expect(files.count > 10, "no sources found under \(sources.path)")
    var missing: [String] = []
    for file in files {
      let text = try String(contentsOf: file, encoding: .utf8)
      for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        let key = String(text[try #require(Range(match.range(at: 1), in: text))])
          .replacingOccurrences(
            of: "\\\"", with: "\"")
        if L10n.ja[key] == nil { missing.append(key) }
      }
    }
    #expect(missing.isEmpty, "untranslated: \(missing)")
  }
}

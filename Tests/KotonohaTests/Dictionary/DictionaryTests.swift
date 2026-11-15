import Foundation
import SQLite3
import Testing

@testable import Kotonoha

@Suite struct WordLookupTests {
  let lookup: WordLookup

  init() throws {
    lookup = WordLookup(
      store: try makeStore(
        entries: [
          (
            1, false,
            entry(["稟議", "禀議"], [("りんぎ", ["*"])], pos: ["n", "vs"], glosses: ["circular"])
          ),
          (2, true, entry(["生物"], [("せいぶつ", ["*"])], pos: ["n"], glosses: ["living thing"])),
          (3, false, entry(["生物", "生もの"], [("なまもの", ["*"])], pos: ["n"], glosses: ["raw food"])),
          (
            4, true, entry(["検討"], [("けんとう", ["*"])], pos: ["n", "vs"], glosses: ["consideration"])
          ),
          (
            5, true,
            entry(["伺う"], [("うかがう", ["*"])], pos: ["v5u"], misc: ["hum"], glosses: ["to visit"])
          ),
          (6, true, entry(["書く"], [("かく", ["*"])], pos: ["v5k"], glosses: ["to write"])),
          (7, true, entry([], [("ノート", ["*"])], pos: ["n"], glosses: ["notebook"])),
          (8, true, entry(["お疲れ様"], [("おつかれさま", ["*"])], pos: ["int"], glosses: ["good work"])),
          (9, true, entry(["食べる"], [("たべる", ["*"])], pos: ["v1"], glosses: ["to eat"])),
        ],
        names: ["佐藤": "surname"]))
  }

  private func matched(_ text: String) -> String? {
    if case .found(let matched, _) = lookup.lookUp(text) { return matched }
    return nil
  }

  @Test func exactMatchListsCommonEntryFirst() throws {
    guard case .found(let matched, let entries) = lookup.lookUp("生物") else {
      Issue.record("not found")
      return
    }
    #expect(matched == "生物")
    #expect(entries.map(\.id) == [2, 3])
    #expect(entries[1].reading(for: "生物") == "なまもの")
  }

  @Test(arguments: [
    ("検討させていただきます", "検討"), ("伺います", "伺う"), ("伺いました", "伺う"), ("書いて", "書く"),
    ("書きませんでした", "書く"), ("書かれました", "書く"), ("食べない", "食べる"), ("お疲れ様です", "お疲れ様"),
    ("稟議を", "稟議"),
  ])
  func findsDictionaryForm(_ text: String, _ expected: String) {
    #expect(matched(text) == expected)
  }

  @Test func doesNotMatchKatakanaPrefixOfUnknownName() {
    #expect(lookup.lookUp("ノートラス") == .notFound)
  }

  @Test func detectsNames() {
    #expect(lookup.lookUp("佐藤") == .name(type: "surname"))
  }
}

@Suite struct DictionaryEntryTests {
  private func decode(_ json: String) throws -> DictionaryEntry {
    try JSONDecoder().decode(DictionaryEntry.self, from: Data(json.utf8))
  }

  @Test func formalityFromMiscTags() throws {
    #expect(
      try decode(entry(["伺う"], [("うかがう", ["*"])], pos: ["v5u"], misc: ["hum"], glosses: ["x"]))
        .formalityLevel == .humble)
    #expect(
      try decode(entry(["召し上がる"], [("めしあがる", ["*"])], pos: ["v5r"], misc: ["hon"], glosses: ["x"]))
        .formalityLevel == .respectful)
    #expect(
      try decode(entry(["稟議"], [("りんぎ", ["*"])], pos: ["n"], glosses: ["x"])).formalityLevel
        == .neutral)
  }

  @Test func readingFollowsKanjiForm() throws {
    let e = try decode(
      entry(["日本", "日本国"], [("にほん", ["日本"]), ("にっぽんこく", ["日本国"])], pos: ["n"], glosses: ["Japan"]))
    #expect(e.reading(for: "日本国") == "にっぽんこく")
    #expect(e.word(matching: "にほん") == "日本")
  }

  @Test func usuallyKanaWordsKeepTheirKana() throws {
    let e = try decode(
      entry(
        ["有難う", "有り難う"], [("ありがとう", ["*"])], pos: ["int"], misc: ["uk"], glosses: ["thank you"]))
    #expect(e.word(matching: "ありがとう") == "ありがとう")
    #expect(e.word(matching: "有難う") == "有難う")
    let k = try decode(entry(["検討"], [("けんとう", ["*"])], pos: ["n"], glosses: ["consideration"]))
    #expect(k.word(matching: "けんとう") == "検討")
  }

  @Test func meaningJoinsTopSenses() throws {
    let e = try decode(
      entry(
        ["検討"], [("けんとう", ["*"])], pos: ["n"],
        glosses: ["consideration", "examination", "investigation", "study"]))
    #expect(e.meaning() == "consideration, examination, investigation")
  }
}

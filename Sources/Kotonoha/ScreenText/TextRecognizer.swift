import CoreGraphics
import Vision

/// On-device text recognition for Screen lookup: the image never leaves the Mac.
enum TextRecognizer {
  /// A recognized line and its box in the image (normalized, origin bottom-left).
  typealias Line = (text: String, box: CGRect)

  /// Recognized text in reading order, lines joined; "" when nothing is found.
  @concurrent static func recognize(_ image: CGImage) async throws -> String {
    try Task.checkCancellation()
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["ja-JP", "en-US"]
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    // A caption takes ~0.1 s warm (~0.3 s cold), so letting a cancelled perform finish and
    // discarding its result is simpler than aborting Vision midway.
    try VNImageRequestHandler(cgImage: image).perform([request])
    try Task.checkCancellation()
    let lines = (request.results ?? []).compactMap { observation in
      observation.topCandidates(1).first.map { (text: $0.string, box: observation.boundingBox) }
    }
    return joinLines(readingOrder(droppingFurigana(lines)))
  }

  /// Leaves out furigana, which Vision reads as separate lines in front of the line they annotate.
  static func droppingFurigana(_ lines: [Line]) -> [Line] {
    lines.filter { line in lines.contains { isFurigana(line, over: $0) } == false }
  }

  /// All kana, at most 0.6 times as tall as `base`, overlapping it horizontally and just above it (a gap under
  /// its own height).
  private static func isFurigana(_ ruby: Line, over base: Line) -> Bool {
    let gap = ruby.box.minY - base.box.maxY
    return ruby.box.height <= base.box.height * 0.6
      && ruby.box.minX < base.box.maxX && base.box.minX < ruby.box.maxX
      && gap > -ruby.box.height / 2 && gap < ruby.box.height
      && ruby.text.isEmpty == false && ruby.text.allSatisfy { $0.isHiragana || $0.isKatakana }
  }

  /// Joins OCR lines: one space only where English wrapped between two words; Japanese wraps mid-sentence, and a
  /// word split at a hyphen keeps the hyphen.
  static func joinLines(_ lines: [String]) -> String {
    var joined = ""
    for line in lines {
      let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let first = line.first else { continue }
      if let last = joined.last, isJapanese(last) == false, isJapanese(first) == false,
        isHyphenBreak(joined, before: first) == false
      {
        joined += " "
      }
      joined += line
    }
    return joined
  }

  private static func isHyphenBreak(_ text: String, before next: Character) -> Bool {
    text.hasSuffix("-") && text.dropLast().last?.isLetter == true && next.isLetter
  }

  /// Orders Vision's boxes (normalized, origin bottom-left) top to bottom, then left to right within a row.
  static func readingOrder(_ lines: [Line]) -> [String] {
    var rows: [[Line]] = []
    for line in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
      if let rowBox = rows.last?.first?.box, line.box.midY >= rowBox.minY {
        rows[rows.count - 1].append(line)
      } else {
        rows.append([line])
      }
    }
    return rows.flatMap { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text) }
  }

  /// Kana, kanji, Japanese punctuation (、。「」【】〜…) and full-width forms (（）：～３).
  private static func isJapanese(_ character: Character) -> Bool {
    character.isKanji || character.isHiragana || character.isKatakana || character == "…"
      || character.unicodeScalars.allSatisfy {
        (0x3000...0x303F).contains($0.value) || (0xFF00...0xFFEF).contains($0.value)
      }
  }
}

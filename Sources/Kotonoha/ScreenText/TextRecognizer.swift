import CoreGraphics
import Vision

/// On-device text recognition for Screen lookup: the image never leaves the Mac.
enum TextRecognizer {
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
    return joinLines(readingOrder(lines))
  }

  /// Joins OCR lines: no space between two Japanese characters (a sentence wrapped over lines), one space otherwise.
  static func joinLines(_ lines: [String]) -> String {
    var joined = ""
    for line in lines {
      let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let first = line.first else { continue }
      if let last = joined.last, !(isJapanese(last) && isJapanese(first)) {
        joined += " "
      }
      joined += line
    }
    return joined
  }

  /// Orders Vision's boxes (normalized, origin bottom-left) top to bottom, then left to right within a row.
  static func readingOrder(_ lines: [(text: String, box: CGRect)]) -> [String] {
    var rows: [[(text: String, box: CGRect)]] = []
    for line in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
      if let rowBox = rows.last?.first?.box, line.box.midY >= rowBox.minY {
        rows[rows.count - 1].append(line)
      } else {
        rows.append([line])
      }
    }
    return rows.flatMap { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text) }
  }

  private static func isJapanese(_ character: Character) -> Bool {
    character.isKanji || character.isHiragana || character.isKatakana
      || "。、「」『』（）！？ー".contains(character)
  }
}

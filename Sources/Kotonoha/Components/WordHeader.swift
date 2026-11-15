import SwiftUI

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

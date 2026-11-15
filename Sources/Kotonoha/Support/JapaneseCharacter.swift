extension Character {
  var isHiragana: Bool { unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) } }
  var isKatakana: Bool { unicodeScalars.allSatisfy { (0x30A0...0x30FF).contains($0.value) } }
  var isKanji: Bool {
    unicodeScalars.allSatisfy {
      (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
        || $0.value == 0x3005
    }
  }
}

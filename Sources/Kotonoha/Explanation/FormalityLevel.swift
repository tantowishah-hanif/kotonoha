/// How polite a Word is, from JMdict's politeness tags (shown as the badge next to the Word).
enum FormalityLevel: String, Codable, CaseIterable, Sendable {
  case casual = "Casual"
  case neutral = "Neutral"
  case polite = "Polite"
  case humble = "Humble"
  case respectful = "Respectful"

  /// The badge text on the card: the English name, or in Japanese mode the same Japanese name as the app's
  /// badge (L10n.ja). The card's CSS colors both spellings.
  func cardLabel(_ language: ExplanationLanguage) -> String {
    guard language == .japanese else { return rawValue }
    return switch self {
    case .casual: "カジュアル"
    case .neutral: "中立"
    case .polite: "丁寧"
    case .humble: "謙譲"
    case .respectful: "尊敬"
    }
  }
}

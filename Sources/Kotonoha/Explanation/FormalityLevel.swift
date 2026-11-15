/// How polite a Word is, from JMdict's politeness tags (shown as the badge next to the Word).
enum FormalityLevel: String, Codable, CaseIterable, Sendable {
  case casual = "Casual"
  case neutral = "Neutral"
  case polite = "Polite"
  case humble = "Humble"
  case respectful = "Respectful"
}

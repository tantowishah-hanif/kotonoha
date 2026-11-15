/// What Claude writes for a dictionary word when AI is on: an i+1 example and a Hint for EN→JP cards.
struct Enrichment: Equatable, Sendable {
  var example: Explanation.Example
  var hint: String
  /// A Japanese definition, in Japanese explanation mode only.
  var meaning = ""
}

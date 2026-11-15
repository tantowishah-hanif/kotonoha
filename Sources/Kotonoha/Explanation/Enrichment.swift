/// What Claude writes for a dictionary word when AI is on: an i+1 example and a Hint for EN→JP cards.
struct Enrichment: Equatable, Sendable {
  var example: Explanation.Example
  var hint: String
  /// A Japanese definition: only for a word the local Japanese definitions don't cover.
  var meaning = ""
  /// The EXAMPLE line has ended (another line follows, or the reply is complete), so it can be shown.
  var exampleComplete = false
}

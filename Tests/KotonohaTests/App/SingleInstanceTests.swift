import Foundation
import Testing

@testable import Kotonoha

@Suite struct SingleInstanceTests {
  private static let launch = Date(timeIntervalSince1970: 1_000_000)

  @Test(
    arguments: [
      (launch - 3600, launch, true),  // started at login, then the installed copy was opened
      (launch + 1, launch, false),  // a newer copy quits this one instead
      (launch, launch, false),  // itself, or two copies launched together: never both quit
      (nil, launch, false),  // an E2E run
      (launch - 3600, nil, false),  // this copy's binary was run directly, not through Launch Services
    ] as [(Date?, Date?, Bool)])
  func quitsOnlyOlderCopies(other: Date?, current: Date?, quits: Bool) {
    #expect(SingleInstance.isOlder(other, than: current) == quits)
  }
}

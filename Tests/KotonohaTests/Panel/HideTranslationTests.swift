import AppKit
import Foundation
import Testing

@testable import Kotonoha

@MainActor
@Suite struct HideTranslationTests {
  @Test func offByDefaultAndPersisted() {
    let defaults = testDefaults()
    #expect(AppSettings(defaults: defaults).hideTranslation == false)
    AppSettings(defaults: defaults).hideTranslation = true
    #expect(AppSettings(defaults: defaults).hideTranslation == true)
  }

  @Test func hiddenUntilRevealedAndHiddenAgainForTheNextWord() throws {
    let app = try makeApp()
    let m = PanelModel(app: app)
    m.open(with: "検討")
    #expect(m.showsTranslation)  // setting off: shown as before
    app.settings.hideTranslation = true
    #expect(!m.showsTranslation)
    m.translationRevealed = true
    #expect(m.showsTranslation)
    m.open(with: "稟議")
    #expect(!m.showsTranslation)  // each lookup starts hidden
  }
}

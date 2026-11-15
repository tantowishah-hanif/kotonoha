import Testing

@testable import Kotonoha

@Suite struct EmojiShortcodeTests {
  @Test(arguments: [
    (":zyuuyou:リマインド:zyuuyou:", "リマインド"),
    ("ご放念ください:dogeza_neko1::big_kansha:", "ご放念ください"),
    ("お送りしておきます！:chance-kira:", "お送りしておきます！"),
    ("本日20:00まで", "本日20:00まで"),
    ("10:30:00に開始", "10:30:00に開始"),
    ("確認", "確認"),
  ])
  func removesChatEmojiCodesOnly(text: String, expected: String) {
    #expect(text.removingEmojiShortcodes == expected)
  }
}

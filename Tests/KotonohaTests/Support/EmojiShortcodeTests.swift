import Testing

@testable import Kotonoha

@Suite struct EmojiShortcodeTests {
  @Test(arguments: [
    (":warning:リマインド:warning:", "リマインド"),
    ("よろしくお願いします:pray::tada:", "よろしくお願いします"),
    ("確認をお願いします！:man-bowing:", "確認をお願いします！"),
    ("本日20:00まで", "本日20:00まで"),
    ("10:30:00に開始", "10:30:00に開始"),
    ("確認", "確認"),
  ])
  func removesChatEmojiCodesOnly(text: String, expected: String) {
    #expect(text.removingEmojiShortcodes == expected)
  }
}

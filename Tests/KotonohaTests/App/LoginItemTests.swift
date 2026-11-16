import AppKit
import Foundation
import Testing

@testable import Kotonoha

@Suite struct LoginItemTests {
  private let installed = "/Users/me/Applications/Kotonoha.app"

  @Test func turnsOnOnceForAnInstalledApp() {
    #expect(LoginItem.shouldEnableOnLaunch(configured: false, isE2E: false, bundlePath: installed))
    #expect(
      LoginItem.shouldEnableOnLaunch(
        configured: false, isE2E: false, bundlePath: "/Applications/Kotonoha.app"))
  }

  @Test func neverAgainAfterTheUserChose() {
    #expect(!LoginItem.shouldEnableOnLaunch(configured: true, isE2E: false, bundlePath: installed))
  }

  @Test(
    arguments: [
      ("/Users/me/Applications/Kotonoha.app", false, true),
      ("/Applications/Kotonoha.app", false, true),
      ("/Users/me/Applications/Kotonoha.app", true, false),  // an E2E run
      ("/Users/me/projects/Kotonoha/build/Kotonoha.app", false, false),
      ("/Users/me/projects/Kotonoha/.build/debug/Kotonoha", false, false),
    ])
  func onlyAnInstalledCopyTouchesTheLoginItem(bundlePath: String, isE2E: Bool, touches: Bool) {
    #expect(LoginItem.isInstalledCopy(isE2E: isE2E, bundlePath: bundlePath) == touches)
  }

  @Test func neverForTestRunsOrBuildCopies() {
    #expect(!LoginItem.shouldEnableOnLaunch(configured: false, isE2E: true, bundlePath: installed))
    for path in [
      "/Users/me/projects/Kotonoha/build/Kotonoha.app",
      "/Users/me/projects/Kotonoha/.build/debug/Kotonoha",
    ] {
      #expect(!LoginItem.shouldEnableOnLaunch(configured: false, isE2E: false, bundlePath: path))
    }
  }
}

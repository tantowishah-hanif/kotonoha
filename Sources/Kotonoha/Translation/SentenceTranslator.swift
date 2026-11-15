import AppKit
import Foundation
import Translation

/// Translates a copied sentence Japanese → English on this Mac (ADR 0006). Never AI, never a web service.
protocol SentenceTranslator: Sendable {
  func status() async -> TranslatorStatus
  func translate(_ text: String) async throws -> String
}

enum TranslatorStatus: Equatable, Sendable {
  case installed
  /// Supported, but the Japanese → English pack isn't downloaded yet.
  case needsDownload
  case unsupported
}

/// Apple's Translation framework. `installedSource` only uses language packs already on the Mac, so the text
/// is translated on-device; the one-time pack download happens in System Settings, not here.
@available(macOS 26, *)
struct AppleTranslator: SentenceTranslator {
  static let source = Locale.Language(identifier: "ja")
  static let target = Locale.Language(identifier: "en")

  func status() async -> TranslatorStatus {
    switch await LanguageAvailability().status(from: Self.source, to: Self.target) {
    case .installed: .installed
    case .supported: .needsDownload
    default: .unsupported
    }
  }

  func translate(_ text: String) async throws -> String {
    let session = TranslationSession(installedSource: Self.source, target: Self.target)
    return try await session.translate(text).targetText
  }
}

/// macOS before 26 has no on-device translation API usable outside a SwiftUI sheet.
struct UnavailableTranslator: SentenceTranslator {
  func status() async -> TranslatorStatus { .unsupported }
  func translate(_ text: String) async throws -> String { throw CancellationError() }
}

/// A canned translation, for end-to-end snapshots and tests.
struct FixedTranslator: SentenceTranslator {
  var availability: TranslatorStatus = .installed
  var text = "The abilities I want to grow at Loglass"

  func status() async -> TranslatorStatus { availability }
  func translate(_ text: String) async throws -> String { self.text }
}

enum Translators {
  static var system: any SentenceTranslator {
    if #available(macOS 26, *) { AppleTranslator() } else { UnavailableTranslator() }
  }

  /// Language & Region, where "Translation Languages…" downloads Japanese and English.
  @MainActor
  static func openLanguageSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")
    {
      NSWorkspace.shared.open(url)
    }
  }
}

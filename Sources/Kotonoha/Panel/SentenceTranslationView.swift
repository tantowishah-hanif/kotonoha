import SwiftUI

/// The sentence's on-device translation (ADR 0006), above its words.
struct SentenceTranslationView: View {
  let model: PanelModel

  var body: some View {
    if model.sentenceTranslation != .idle {
      VStack(alignment: .leading, spacing: 6) {
        Label(tr("Translation"), systemImage: "character.bubble")
          .font(.caption).foregroundStyle(.secondary)
        switch model.sentenceTranslation {
        case .idle: EmptyView()
        case .running:
          HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(tr("Translating on this Mac…")).foregroundStyle(.secondary)
          }
        case .done(let text):
          if model.showsTranslation {
            Text(text).font(.title3).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
              .transition(.opacity)
          } else {
            ShowTranslationButton(model: model)
          }
        case .needsDownload(let waiting):
          Text(
            waiting
              ? tr("Waiting for Japanese and English to finish downloading…")
              : tr(
                "To translate on this Mac, download Japanese and English once in System Settings → Language & Region → Translation Languages."
              )
          )
          .font(.callout).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          Button(waiting ? tr("Open System Settings") : tr("Download Languages…")) {
            model.downloadTranslationLanguages()
          }
          .controlSize(.small)
        case .unavailable(let message):
          Text(message).font(.callout).foregroundStyle(.secondary)
        }
      }
      .padding(10)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
  }
}

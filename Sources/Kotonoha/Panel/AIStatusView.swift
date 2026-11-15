import SwiftUI

/// The AI call's progress (with elapsed seconds) or its failure; nothing when idle or done.
struct AIStatusView: View {
  let progress: PanelModel.Progress

  var body: some View {
    switch progress {
    case .running(let since):
      TimelineView(.periodic(from: since, by: 0.5)) { context in
        HStack(spacing: 6) {
          ProgressView().controlSize(.mini)
          Text(
            tr(
              "AI is writing an example… %@s",
              context.date.timeIntervalSince(since).formatted(.number.precision(.fractionLength(0)))
            ))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(
        .orange)
    case .idle, .done:
      EmptyView()
    }
  }
}

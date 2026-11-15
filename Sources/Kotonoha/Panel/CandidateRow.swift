import SwiftUI

/// One word of an extracted sentence: a checkbox, its Reading and Meaning, and whether it's new. Hovering
/// shows it in the Word preview; ↗ opens it in a panel.
struct CandidateRow: View {
  let model: PanelModel
  let candidate: WordExtractor.Candidate
  let open: (String) -> Void
  @State private var isHovered = false

  var body: some View {
    let isSelected = model.selectedCandidates.contains(candidate.id)
    let isFull = model.selectedCandidates.count >= PanelModel.maxWordsToOpen
    let isPreviewed = model.wordPreview?.candidate == candidate
    HStack(spacing: 6) {
      Toggle(isOn: Binding(get: { isSelected }, set: { _ in model.toggle(candidate) })) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(candidate.word).font(.body.weight(.medium))
          if candidate.reading != candidate.word {
            Text(candidate.reading).font(.caption).foregroundStyle(.secondary)
          }
          Text(candidate.meaning).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          Spacer(minLength: 4)
          statusTag
        }
      }
      .disabled(!isSelected && isFull)
      Button {
        open(candidate.word)
      } label: {
        Image(systemName: "arrow.up.forward.square")
      }
      .buttonStyle(.borderless)
      .help(tr("Open in panel"))
      .opacity(isHovered || isPreviewed ? 1 : 0)
    }
    .padding(.horizontal, 4)
    .frame(height: 22)
    .background(
      isPreviewed ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 5)
    )
    .contentShape(Rectangle())
    .onHover { hovering in
      isHovered = hovering
      if hovering { model.preview(candidate) }
    }
  }

  @ViewBuilder private var statusTag: some View {
    switch model.candidateStatus[candidate.id] ?? .checking {
    case .checking: ProgressView().controlSize(.mini)
    case .new: SourceTag(tr("New"))
    case .known: SourceTag(tr("Known"))
    case .inAnki(let deck): SourceTag(tr("In %@", DeckName.split(deck).name))
    case .notInDictionary: SourceTag(tr("Not in dictionary"))
    }
  }
}

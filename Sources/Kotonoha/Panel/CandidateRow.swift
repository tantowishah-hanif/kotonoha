import SwiftUI

/// One word of an extracted sentence: a checkbox, its Reading and Meaning, and whether it's new.
struct CandidateRow: View {
  let model: PanelModel
  let candidate: WordExtractor.Candidate

  var body: some View {
    let isSelected = model.selectedCandidates.contains(candidate.id)
    let isFull = model.selectedCandidates.count >= PanelModel.maxWordsToOpen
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

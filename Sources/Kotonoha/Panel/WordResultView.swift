import SwiftUI

/// The Explanation of one Word: header, Meaning, Example, Hint and the Add bar.
struct WordResultView: View {
  let model: PanelModel
  let extractSentence: (String) -> Void

  var body: some View {
    if let draft = model.draft {
      VStack(alignment: .leading, spacing: 12) {
        WordHeader(word: draft.dictionaryForm, reading: draft.reading, level: draft.formalityLevel)
        VStack(alignment: .leading, spacing: 2) {
          Text(draft.meaningEn).font(.title3)
          if model.app.settings.effectiveExplanationLanguage == .japanese,
            !model.englishGloss.isEmpty, model.englishGloss != draft.meaningEn
          {
            Text(model.englishGloss).font(.callout).foregroundStyle(.secondary)
          }
        }
        ExampleCard(model: model, draft: draft, extractSentence: extractSentence)
        if model.directions.enToJp, !draft.hint.isEmpty {
          Label(tr("EN→JP hint: %@", draft.hint), systemImage: "lightbulb")
            .font(.callout).foregroundStyle(.secondary)
        }
        AddBar(model: model)
      }
      .textSelection(.enabled)
    }
  }
}

import SwiftUI

/// Picks one of several Dictionary entries for the same text (生物: せいぶつ / なまもの).
struct EntryPicker: View {
  let model: PanelModel
  let entries: [DictionaryEntry]
  let matched: String

  var body: some View {
    Picker(
      tr("Entry"),
      selection: Binding(
        get: { model.selectedEntryID ?? entries[0].id },
        set: { model.select(entryID: $0) })
    ) {
      ForEach(entries) { entry in
        let word = entry.word(matching: matched)
        Text("\(word)【\(entry.reading(for: word))】 \(model.shortMeaning(of: entry))").tag(entry.id)
      }
    }
    .pickerStyle(.radioGroup)
    .labelsHidden()
  }
}

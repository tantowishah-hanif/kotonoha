import SwiftUI

/// Card directions, Add to Anki, and the add or duplicate status below them.
struct AddBar: View {
  @Bindable var model: PanelModel

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Divider()
      HStack(spacing: 12) {
        Toggle(tr("JP→EN"), isOn: $model.directions.jpToEn)
        Toggle(tr("EN→JP"), isOn: $model.directions.enToJp)
        Spacer()
        Button {
          model.addToAnki()
        } label: {
          HStack(spacing: 6) {
            Text(model.add == .adding ? tr("Adding…") : tr("Add to Anki"))
            KeyHint("⌘↩", onAccent: true)
          }
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!model.canAdd)
      }
      status
    }
  }

  @ViewBuilder private var status: some View {
    switch model.add {
    case .added(let message):
      Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
    case .failed(let message):
      Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(
        .callout)
    case .idle, .adding:
      switch model.duplicate {
      case .blocked(let deck):
        Label(tr("Already in %@", DeckName.split(deck).name), systemImage: "checkmark.circle")
          .foregroundStyle(.secondary).font(.callout)
      case .otherReadings(let readings):
        Label(
          tr("Same word with another reading in Anki: %@", readings.joined(separator: ", ")),
          systemImage: "info.circle"
        ).foregroundStyle(.secondary).font(.callout)
      case .unavailable:
        Label(tr("Couldn't check Anki for duplicates."), systemImage: "questionmark.circle")
          .foregroundStyle(.secondary).font(.callout)
      case .checking, .none:
        EmptyView()
      }
    }
  }
}

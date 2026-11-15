import SwiftUI

/// The panel's search box: looks up as you type, grows to 3 lines, then scrolls.
struct PanelSearchField: View {
  @Bindable var model: PanelModel

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        .padding(.top, 3)
      // TextKit 1 view: SwiftUI's text fields (TextKit 2) balance wrapped lines and leave the right side empty.
      // Grows with the text up to 3 lines, then scrolls. Return looks up; Shift-Return adds a line break.
      SearchTextView(
        text: $model.copiedText, isComposing: $model.isComposing, onSubmit: { model.lookUp() },
        onTab: { model.focusWordList() }
      )
      .frame(height: SearchFieldMetrics.height(for: model.copiedText))
      .overlay(alignment: .topLeading) {
        if model.showsPlaceholder {
          Text(tr("Japanese word or sentence"))
            .font(.title3)
            .foregroundStyle(.tertiary)
            .padding(.leading, SearchFieldMetrics.textInset)
            .allowsHitTesting(false)
        }
      }
      .onChange(of: model.copiedText) { model.textChanged() }
      Button(tr("Clear"), systemImage: "xmark.circle.fill", action: model.clearSearch)
        .labelStyle(.iconOnly)
        .foregroundStyle(.tertiary)
        .buttonStyle(.plain)
        .help(tr("Clear"))
        .padding(.top, 3)
        .opacity(model.copiedText.isEmpty ? 0 : 1)
        .disabled(model.copiedText.isEmpty)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
  }
}

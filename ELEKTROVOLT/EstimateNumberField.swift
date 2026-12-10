import SwiftUI

// Keep editing text separate from the numeric model. Both decimal separators
// work, including a value still focused when the user presses Save.
struct EstimateNumberField: View {
    let title: String
    @Binding var value: Double
    @State private var text: String
    init(title: String, value: Binding<Double>) {
        self.title = title; _value = value
        _text = State(initialValue: value.wrappedValue.formatted(.number.locale(Locale(identifier: "pl_PL")).grouping(.never)))
    }
    var body: some View {
        LabeledContent(title) {
            TextField(title, text: Binding(get: { text }, set: { next in
                text = next
                value = EstimateDecimal.parse(next) ?? .nan
            })).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .accessibilityLabel(title)
        }
    }
}

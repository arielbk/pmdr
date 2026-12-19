import AppKit
import SwiftUI

/// A native segmented control whose selected segment is Paper's neutral gray
/// instead of the system accent colour. SwiftUI's `.segmented` picker offers
/// no way to change that colour, so this wraps `NSSegmentedControl`.
struct BezelSegmentedPicker<Value: Hashable>: NSViewRepresentable {
    let label: String
    let options: [Value]
    let title: (Value) -> String
    @Binding var selection: Value

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: options.map(title),
            trackingMode: .selectOne,
            target: context.coordinator,
            action: #selector(Coordinator.changed(_:))
        )
        control.selectedSegmentBezelColor = WindowPalette.selectedSegment
        control.setAccessibilityLabel(label)
        control.setContentHuggingPriority(.required, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        control.selectedSegment = options.firstIndex(of: selection) ?? -1
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: BezelSegmentedPicker

        init(parent: BezelSegmentedPicker) { self.parent = parent }

        @MainActor @objc func changed(_ sender: NSSegmentedControl) {
            guard parent.options.indices.contains(sender.selectedSegment) else { return }
            parent.selection = parent.options[sender.selectedSegment]
        }
    }
}

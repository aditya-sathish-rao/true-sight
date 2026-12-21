import AppKit
import SwiftUI

/// The menu bar item: one compact template glyph, the attention triangle when anything needs the
/// user and the bolt otherwise. It never animates; the swap is an instant change.
///
/// The short readout lives in the accessibility label, so VoiceOver still speaks the counts and
/// spend while the bar itself stays a single glyph.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let readout = model.readout
        Image(systemName: readout.symbolName)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(readout.accessibilityLabel)
            .help("True Sight")
            // Nothing in the bar animates, the swap to the attention glyph included: it is an
            // instant swap, so no inherited animation may land on it.
            .transaction { $0.animation = nil }
    }
}

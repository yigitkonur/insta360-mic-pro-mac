import SwiftUI

extension View {
    /// Applies `.borderedProminent` (and optional tint) only while `enabled` is `true`,
    /// falling back to `.bordered` + `.disabled(true)` when unavailable so macOS 26 Tahoe
    /// never renders low-contrast blue-on-blue disabled capsules that appear clickable.
    @ViewBuilder
    func prominentWhenEnabled(_ enabled: Bool, tint: Color? = nil) -> some View {
        if enabled {
            if let tint {
                self
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
            } else {
                self
                    .buttonStyle(.borderedProminent)
            }
        } else {
            self
                .buttonStyle(.bordered)
                .disabled(true)
        }
    }
}

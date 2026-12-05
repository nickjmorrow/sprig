import SharedUI
import SprigCore
import SwiftUI

/// What Sprig understood from the search, one chip per part. A chip's × takes that part back out of the search.
struct QueryChips: View {
    let chips: [ParsedQuery.Chip]
    let onRemove: (ParsedQuery.Chip) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chips) { chip in
                    FilterChip(chip.label, trailingSystemImage: "xmark", isOn: true, look: .soft) { onRemove(chip) }
                    .accessibilityLabel("Remove \(chip.label)")
                }
            }
            .padding(.horizontal, Space.l)
        }
    }
}

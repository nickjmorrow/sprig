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
                    Button { onRemove(chip) } label: {
                        HStack(spacing: Space.xs) {
                            Text(chip.label)
                            Image(systemName: "xmark").imageScale(.small).fontWeight(.semibold)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ThemeColor.accent)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, Space.xs)
                        .background(ThemeOverlay.selection, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Remove \(chip.label)")
                }
            }
            .padding(.horizontal, Space.l)
        }
    }
}

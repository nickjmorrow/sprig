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
                        HStack(spacing: 4) {
                            Text(chip.label)
                            Image(systemName: "xmark").imageScale(.small).fontWeight(.semibold)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.accent.opacity(0.15)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(chip.label)")
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

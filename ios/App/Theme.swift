import SharedUI
import SwiftUI

/// Sprig's colors as plain `Color`s, for the few APIs that need one: a tint, an attributed string, a ternary
/// with a system color. Views use `ThemeColor` roles. The values live in SharedUI's `.sprig` theme, which keeps
/// the system's grounds and labels and adds the icon's sage and teal as the accent.
enum Theme {
    static let bg = SharedTheme.sprig.color(.background)
    static let text = SharedTheme.sprig.color(.text)
    static let dim = SharedTheme.sprig.color(.dim)
    static let accent = SharedTheme.sprig.color(.accent)
    static let star = SharedTheme.sprig.color(.record)
}

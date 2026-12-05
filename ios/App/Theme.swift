import SharedUI
import SwiftUI

/// Sprig's colors, passed through from SharedUI's `.sprig` theme: the system's grounds and labels, plus the
/// icon's sage and teal as the accent. Views use `ThemeColor` roles; these are for code that needs a `Color`.
enum Theme {
    static let bg = SharedTheme.sprig.color(.background)
    static let card = SharedTheme.sprig.color(.card)
    static let control = SharedTheme.sprig.color(.field)
    static let line = SharedTheme.sprig.color(.line)
    static let text = SharedTheme.sprig.color(.text)
    static let dim = SharedTheme.sprig.color(.dim)
    static let accent = SharedTheme.sprig.color(.accent)
    static let star = SharedTheme.sprig.color(.record)
    static let onAccent = SharedTheme.sprig.color(.onAccent)
}

import SharedUI
import SprigCore
import SwiftUI

struct ItemRow: View {
    let item: Item
    /// While searching, the row shows the passage that matched with these words picked out.
    var searchTerms: [String] = []
    /// A selected row on the Mac sits on the accent highlight, where fixed colors wash out.
    @Environment(\.backgroundProminence) private var prominence
    private var isHighlighted: Bool { prominence == .increased }

    /// In the shared row frame, so its padding matches every other row; in a `List`, give it
    /// `.listRowInsets(EdgeInsets())` so the frame's padding is the only padding.
    var body: some View {
        ListRowFrame {
            content
        }
    }

    /// The words, and the story's picture beside them when it has one.
    private var content: some View {
        HStack(alignment: .top, spacing: Space.m) {
            words
            if let url = item.imageURL { StoryThumbnail(url: url) }
        }
        .accessibilityElement(children: .combine)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(item.displayTitle)
                    .textRole(.callout, weight: .semibold)
                    .foregroundStyle(isFinished ? ThemeColor.dim : ThemeColor.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if item.favorite {
                    Spacer(minLength: 0)
                    Image(systemName: "star.fill")
                        .textRole(.caption)
                        .foregroundStyle(isHighlighted ? ThemeColor.text : ThemeColor.record)
                        .accessibilityLabel("Starred")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !searchTerms.isEmpty && !item.excerpt.isEmpty {
                Text(highlighted(item.excerpt))
                    .textRole(.secondary)
                    .foregroundStyle(ThemeColor.dim)
                    .lineLimit(3)
            }
            meta
        }
    }

    private var isFinished: Bool { item.isFinished }

    /// Where it's from and how long it is, then its topic in the group's colour.
    private var meta: some View {
        HStack(spacing: Space.xs) {
            Text(item.displaySite).lineLimit(1)
            Text("·").accessibilityHidden(true)
            switch item.status {
            case .pending:
                ProgressView().controlSize(.mini)
                Text("Fetching")
            case .failed:
                Label("Couldn't fetch", systemImage: "exclamationmark.triangle")
                    .labelStyle(.titleAndIcon)
            case .webOnly where item.kind == .video:
                // A video's length reads as the text, with the play mark, so it stands apart from a reading time.
                HStack(spacing: Space.xxs) {
                    Image(systemName: "play.fill").imageScale(.small).accessibilityHidden(true)
                    Text(item.videoLength).monospacedDigit()
                }
                .fontWeight(.medium)
                .foregroundStyle(isFinished ? ThemeColor.dim : ThemeColor.text)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Video, \(item.videoLength)")
            case .webOnly:
                Label("Link only", systemImage: "link").labelStyle(.titleAndIcon)
            case .ready:
                readingTime
            }
            Spacer(minLength: Space.s)
            if let topic = item.topics.first { TopicChip(topic) }
        }
        .textRole(.footnote)
        .foregroundStyle(ThemeColor.dim)
        .lineLimit(1)
    }

    @ViewBuilder
    private var readingTime: some View {
        if isFinished {
            Text("Read")
                .fontWeight(.medium)
                .foregroundStyle(isHighlighted ? ThemeColor.text : ThemeColor.done)
        } else if item.progress > 0.02 {
            Text("\(minutesLeft) min left")
                .fontWeight(.semibold)
                .foregroundStyle(isHighlighted ? ThemeColor.text : ThemeColor.accent)
                .monospacedDigit()
        } else {
            Text("\(item.minutes) min").monospacedDigit().fixedSize()
        }
    }

    private var minutesLeft: Int {
        max(1, Int((Double(item.minutes) * (1 - item.progress)).rounded(.up)))
    }

    private func highlighted(_ passage: String) -> AttributedString {
        var text = AttributedString(passage)
        for term in searchTerms {
            var searchStart = text.startIndex
            while let match = text[searchStart...].range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) {
                text[match].foregroundColor = Theme.text
                text[match].font = .subheadline.weight(.semibold)
                if !isHighlighted { text[match].backgroundColor = SharedTheme.sprig.color(.selection) }
                searchStart = match.upperBound
            }
        }
        return text
    }
}

/// Puts the story's address on the clipboard.
@MainActor func copyLink(to item: Item) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(item.url, forType: .string)
    #else
    UIPasteboard.general.string = item.url
    #endif
}

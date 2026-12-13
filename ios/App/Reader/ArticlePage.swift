import Foundation
import SprigCore

/// The reader's HTML and scroll-progress script, shared by the iPhone and Mac web views.
enum ArticlePage {
    static let fontSizes = [16, 18, 20]
    /// The step a reader opens at until he picks another: the middle size.
    static let defaultFontStep = 1

    /// Posts how far down the page you are (0...1) to the `progress` message handler, at most every 250 ms.
    static let progressScript = """
    let pending = false;
    addEventListener('scroll', () => {
      if (pending) return;
      pending = true;
      setTimeout(() => {
        pending = false;
        const room = document.documentElement.scrollHeight - innerHeight;
        webkit.messageHandlers.progress.postMessage(room > 0 ? Math.max(0, Math.min(1, scrollY / room)) : 1);
      }, 250);
    }, { passive: true });
    """

    static func html(for item: Item, fontSize: Int, extraCSS: String = "") -> String {
        let stylesheet = Bundle.main.url(forResource: "reader", withExtension: "css")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let byline = ([item.displaySite] + item.topics.prefix(1)).map(escape).joined(separator: " · ")
        let title = item.kind == .tweet ? "" : "<h1 class=\"title\">\(escape(item.displayTitle))</h1>"
        // Archiving is always his tap: here when he reaches the end, or in the toolbar at any point.
        let archive = item.location == .archive ? "" : """
            <button class="archive" onclick="webkit.messageHandlers.archive.postMessage(null)">\(archiveGlyph)Archive</button>
            """
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>\(stylesheet) :root { --size: \(fontSize)px; } \(extraCSS)</style></head>
        <body>\(title)<p class="byline">\(byline) · <b>\(item.minutes) min</b></p>\(item.contentHtml)\(archive)</body></html>
        """
    }

    /// An archive box in the button's own colour.
    private static let archiveGlyph = """
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" \
    stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="5" rx="1.5"/>\
    <path d="M5 9v9a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V9"/><path d="M10 13h4"/></svg>
    """

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

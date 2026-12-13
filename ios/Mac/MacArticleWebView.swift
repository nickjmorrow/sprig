import SprigCore
import SwiftUI
import WebKit

/// The Mac twin of ArticleWebView: renders the cleaned HTML, reports how far you've read, and opens
/// clicked links in the default browser. A new story gets a new view (the caller sets `.id`).
struct MacArticleWebView: NSViewRepresentable {
    let item: Item
    let fontSize: Int
    let initialProgress: Double
    let onProgress: (Double) -> Void
    /// The Archive button at the end of the article was pressed.
    let onArchive: () -> Void

    /// The page draws no background, so the window color (not pure black) shows in dark mode.
    private static let extraCSS = """
        html, body { background: transparent; } body { padding-top: 36px; }
        .archive { max-width: 320px; margin-left: auto; margin-right: auto; }
        @media (prefers-color-scheme: dark) { :root { --card: rgba(255,255,255,0.07); --field: rgba(255,255,255,0.07); } }
        """

    func makeCoordinator() -> Coordinator { Coordinator(onProgress: onProgress, onArchive: onArchive) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "progress")
        configuration.userContentController.add(context.coordinator, name: "archive")
        configuration.userContentController.addUserScript(WKUserScript(
            source: ArticlePage.progressScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = .clear
        webView.navigationDelegate = context.coordinator
        context.coordinator.initialProgress = initialProgress
        context.coordinator.fontSize = fontSize
        if item.kind == .pdf, let url = URL(string: item.url) {
            // The web view shows a PDF itself; it needs the network, unlike a saved article.
            webView.load(URLRequest(url: url))
        } else {
            webView.loadHTMLString(
                ArticlePage.html(for: item, fontSize: fontSize, extraCSS: Self.extraCSS),
                baseURL: URL(string: item.url)
            )
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.fontSize != fontSize else { return }
        context.coordinator.fontSize = fontSize
        webView.evaluateJavaScript("document.documentElement.style.setProperty('--size', '\(fontSize)px')")
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator _: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "progress")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "archive")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let onProgress: (Double) -> Void
        let onArchive: () -> Void
        var initialProgress = 0.0
        var fontSize = 17

        init(onProgress: @escaping (Double) -> Void, onArchive: @escaping () -> Void) {
            self.onProgress = onProgress
            self.onArchive = onArchive
        }

        func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "archive" {
                onArchive()
            } else if let value = message.body as? Double {
                onProgress(min(1, max(0, value)))
            }
        }

        func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
            guard initialProgress > 0.01 else { return }
            webView.evaluateJavaScript(
                "scrollTo(0, \(initialProgress) * (document.documentElement.scrollHeight - innerHeight))"
            )
        }

        func webView(
            _: WKWebView, decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}

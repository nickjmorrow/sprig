import SharedUI
import SprigCore
import SwiftUI

/// The right column: one story, with its actions in a pill at its top right. The caller sets `.id(itemID)`,
/// so each story gets fresh state and its own scroll position.
struct MacReaderView: View {
    let itemID: String

    @EnvironmentObject private var engine: SyncEngine
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("reader.fontStep") private var fontStep = 0
    @State private var item: Item?
    @State private var progress = 0.0
    /// What the store holds, so a change made elsewhere (Mark as Unread) isn't undone by closing.
    @State private var storedProgress = 0.0
    @State private var startProgress = 0.0
    @State private var editingTopics = false

    var body: some View {
        ZStack(alignment: .top) {
            ThemeColor.background.view.ignoresSafeArea()
            if let item {
                content(item)
                progressBar
            }
        }
        .overlay(alignment: .topTrailing) {
            if let item { controls(item).padding(.top, Space.s).padding(.trailing, Space.l) }
        }
        .sheet(isPresented: $editingTopics) {
            if let item { TopicsSheet(item: item).sharedTheme(.sprig) }
        }
        .task { await observe() }
        .onDisappear(perform: leave)
        .onChange(of: scenePhase) { if scenePhase != .active { saveProgress() } }
    }

    @ViewBuilder
    private func content(_ item: Item) -> some View {
        if item.status == .ready, !item.contentHtml.isEmpty || item.kind == .pdf {
            MacArticleWebView(
                item: item,
                fontSize: ArticlePage.fontSizes[min(max(fontStep, 0), ArticlePage.fontSizes.count - 1)],
                initialProgress: startProgress,
                onProgress: { progress = $0 },
                onArchive: { engine.archive(item) }
            )
        } else {
            LinkOnlyView(item: item, onRetry: { retry(item) })
        }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(ThemeColor.accent)
                .frame(width: proxy.size.width * progress, height: 2)
                .animate(Motion.press, value: progress)
        }
        .frame(height: 2)
    }

    /// The story's controls: a small pill at the article's top right, in place of a window toolbar.
    private func controls(_ item: Item) -> some View {
        HStack(spacing: Space.xxs) {
            if item.kind == .article {
                Menu {
                    Button("Smaller Text", systemImage: "textformat.size.smaller") { fontStep = max(fontStep - 1, 0) }
                        .disabled(fontStep <= 0)
                    Button("Bigger Text", systemImage: "textformat.size.larger") {
                        fontStep = min(fontStep + 1, ArticlePage.fontSizes.count - 1)
                    }
                    .disabled(fontStep >= ArticlePage.fontSizes.count - 1)
                } label: {
                    pillIcon("textformat.size")
                }
                .help("Text Size")
            }
            Button { engine.update(item, PatchChanges(favorite: !item.favorite)) } label: {
                pillIcon(item.favorite ? "star.fill" : "star").foregroundStyle(item.favorite ? ThemeColor.record : ThemeColor.dim)
            }
            .help(item.favorite ? "Unstar" : "Star")
            if item.location != .archive {
                Button { engine.archive(item) } label: { pillIcon("archivebox") }
                    .help("Archive")
            }
            Menu {
                Button(item.kind == .tweet ? "Open in X" : "Open Original", systemImage: "safari", action: openOriginal)
                Button("Copy Link", systemImage: "link") { copyLink(to: item) }
                if let url = URL(string: item.url) {
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                }
                Divider()
                Button("Mark as Unread", systemImage: "circlebadge") { engine.update(item, PatchChanges(progress: 0)) }
                Button("Edit Topics", systemImage: "tag") { editingTopics = true }
                if item.status == .failed {
                    Button("Try Again", systemImage: "arrow.clockwise") { retry(item) }
                }
            } label: {
                pillIcon("ellipsis")
            }
            .help("More")
        }
        .buttonStyle(.plain)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(ThemeColor.dim)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(ThemeColor.line.opacity(0.5)))
    }

    private func pillIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.body.weight(.medium))
            .frame(width: 30, height: 26)
            .contentShape(Rectangle())
    }

    private func openOriginal() {
        if let item, let url = URL(string: item.url) { NSWorkspace.shared.open(url) }
    }

    private func observe() async {
        guard let first = try? engine.store.item(id: itemID) else { return }
        item = first
        progress = first.progress
        storedProgress = first.progress
        startProgress = first.progress
        // Keep the screen current while the server finishes fetching or re-tags it, and the toolbar
        // in step with changes made from the list or the Story menu.
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
            guard let latest = try? engine.store.item(id: itemID) else { continue }
            if latest.progress != storedProgress {
                // Changed outside the reader (Mark as Unread): follow it rather than overwrite it.
                storedProgress = latest.progress
                progress = latest.progress
            }
            if latest != item { item = latest }
        }
    }

    /// Leaving only saves how far you read. A finished story stays put until you archive it yourself.
    private func leave() {
        saveProgress()
    }

    private func saveProgress() {
        guard let item, abs(progress - storedProgress) > 0.01 else { return }
        storedProgress = progress
        engine.update(item, PatchChanges(progress: progress))
    }

    private func retry(_ item: Item) {
        Task {
            if let refreshed = try? await engine.api.retry(id: item.id) {
                try? engine.store.upsert([refreshed])
                self.item = refreshed
            }
        }
    }
}

/// Pages Sprig couldn't read itself: paywalls, PDFs, failed fetches.
private struct LinkOnlyView: View {
    let item: Item
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.displaySite).font(.footnote.weight(.semibold)).foregroundStyle(ThemeColor.dim)
            Text(item.displayTitle)
                .font(.system(.title, design: .serif, weight: .bold))
                .foregroundStyle(ThemeColor.text)
            Text(message).textRole(.callout).foregroundStyle(ThemeColor.dim)
            if item.status == .pending {
                ProgressView().controlSize(.small)
            } else {
                Button { if let url = URL(string: item.url) { NSWorkspace.shared.open(url) } } label: {
                    Label(openLabel, systemImage: item.kind == .video ? "play.fill" : "safari")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if item.status == .failed {
                    Button("Try Again", action: onRetry)
                }
            }
            Spacer()
        }
        .padding(Space.xxl)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
    }

    private var openLabel: String {
        switch item.kind {
        case .tweet: "Open in X"
        case .video: "Watch on YouTube"
        case .article, .pdf: "Read on the Web"
        }
    }

    private var message: String {
        switch item.status {
        case .pending: "Fetching…"
        case .failed: "Sprig couldn't fetch this page."
        case .ready, .webOnly: item.kind == .video ? "A \(item.videoLength) video." : "This one reads best on the web."
        }
    }
}

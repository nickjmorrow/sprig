import ImageIO
import SharedUI
import SwiftUI

/// A story's picture at the trailing edge of its row: a fixed square, so the row keeps its height while it loads and
/// the list doesn't jump. A row with no picture draws none of this.
struct StoryThumbnail: View {
    let url: URL
    static let side: CGFloat = 56

    @State private var phase = Phase.loading
    @Environment(\.displayScale) private var displayScale

    private enum Phase: Equatable { case loading, loaded(CGImage), failed }

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.xs, style: .continuous)
            .fill(phase == .loading ? AnyShapeStyle(ThemeColor.field) : AnyShapeStyle(.clear))
            .overlay {
                if case let .loaded(image) = phase {
                    Image(decorative: image, scale: displayScale).resizable().scaledToFill()
                }
            }
            .frame(width: Self.side, height: Self.side)
            .clipShape(.rect(cornerRadius: Radius.xs, style: .continuous))
            .task(id: url) {
                let image = await ThumbnailCache.shared.image(for: url, side: Self.side * displayScale)
                phase = image.map(Phase.loaded) ?? .failed
            }
            .accessibilityHidden(true)
    }
}

/// Pictures for the lists, fetched once: scaled down to the thumbnail's size and kept in memory, with the downloads
/// kept on disk (Caches) so a relaunch doesn't fetch them again.
actor ThumbnailCache {
    static let shared = ThumbnailCache()

    private let memory = NSCache<NSString, CGImage>()
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "Thumbnails", directoryHint: .isDirectory)
        configuration.urlCache = URLCache(memoryCapacity: 4 << 20, diskCapacity: 200 << 20, directory: folder)
        // A story's picture doesn't change; a cached copy is always good enough.
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    init() {
        memory.countLimit = 300
    }

    func image(for url: URL, side: CGFloat) async -> CGImage? {
        let key = "\(url.absoluteString)@\(Int(side))" as NSString
        if let cached = memory.object(forKey: key) { return cached }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let image = Self.thumbnail(of: data, side: side) else { return nil }
        memory.setObject(image, forKey: key)
        return image
    }

    /// Decodes only as many pixels as the square needs. The picture fills the square, so its shorter side must cover
    /// it; a wide one gets up to three times that on its long side.
    static func thumbnail(of data: Data, side: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(side * 3),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

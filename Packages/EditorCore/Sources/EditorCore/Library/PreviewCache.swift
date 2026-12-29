import CoreGraphics
import Synchronization

/// Renditions of photos seen recently, kept in memory so a photo being opened shows
/// at once while its original loads: the grid's and filmstrip's thumbnails, and
/// sharper previews fetched ahead for the photos either side of the open one.
///
/// Entries are matched by `PhotoAsset.thumbnailKey`, so a photo whose edit changed
/// never shows its old look. Each kind has its own memory budget, least recently
/// used first out.
public final class PreviewCache: Sendable {
    /// The long edge, in pixels, the editor asks for while the original loads.
    public static let previewPixels = 1600

    private struct Entry {
        var key: String
        var image: CGImage
        var cost: Int
    }

    /// One kind of rendition, by photo ID, with a byte budget.
    private struct Tier {
        let limit: Int
        var entries: [String: Entry] = [:]
        /// Least recently used first.
        var order: [String] = []
        var cost = 0

        func entry(for asset: PhotoAsset) -> Entry? {
            entries[asset.id].flatMap { $0.key == asset.thumbnailKey ? $0 : nil }
        }

        mutating func insert(_ image: CGImage, for asset: PhotoAsset) {
            remove(asset.id)
            let entry = Entry(key: asset.thumbnailKey, image: image, cost: image.bytesPerRow * image.height)
            guard entry.cost <= limit else { return }
            entries[asset.id] = entry
            order.append(asset.id)
            cost += entry.cost
            while cost > limit, let oldest = order.first { remove(oldest) }
        }

        mutating func touch(_ id: String) {
            guard let index = order.firstIndex(of: id) else { return }
            order.append(order.remove(at: index))
        }

        mutating func remove(_ id: String) {
            guard let removed = entries.removeValue(forKey: id) else { return }
            cost -= removed.cost
            order.removeAll { $0 == id }
        }
    }

    private struct State {
        var thumbnails: Tier
        var previews: Tier
    }

    private let state: Mutex<State>

    /// - Parameters:
    ///   - thumbnailBytes: The budget for grid and filmstrip tiles.
    ///   - previewBytes: The budget for previews fetched ahead (a 1600 px preview
    ///     is about 7 MB).
    public init(thumbnailBytes: Int = 24 << 20, previewBytes: Int = 40 << 20) {
        state = Mutex(State(thumbnails: Tier(limit: thumbnailBytes), previews: Tier(limit: previewBytes)))
    }

    /// A grid or filmstrip tile. A smaller tile of the same look doesn't replace a
    /// larger one (the grid's tiles are bigger than the filmstrip's), and a tile cut
    /// to another shape than the photo's (a square crop) isn't kept.
    public func noteThumbnail(_ image: CGImage, for asset: PhotoAsset) {
        guard Self.hasShape(of: asset, image) else { return }
        state.withLock { state in
            if let kept = state.thumbnails.entry(for: asset), Self.longEdge(kept.image) > Self.longEdge(image) {
                state.thumbnails.touch(asset.id)
                return
            }
            state.thumbnails.insert(image, for: asset)
        }
    }

    /// A sharper preview, fetched ahead or shown by the editor.
    public func insertPreview(_ image: CGImage, for asset: PhotoAsset) {
        state.withLock { $0.previews.insert(image, for: asset) }
    }

    /// The sharpest kept rendition of the photo as it looks now, if any.
    public func image(for asset: PhotoAsset) -> CGImage? {
        state.withLock { state in
            let preview = state.previews.entry(for: asset)?.image
            let thumbnail = state.thumbnails.entry(for: asset)?.image
            if preview != nil { state.previews.touch(asset.id) }
            if thumbnail != nil { state.thumbnails.touch(asset.id) }
            switch (preview, thumbnail) {
            case let (preview?, thumbnail?): return Self.longEdge(thumbnail) > Self.longEdge(preview) ? thumbnail : preview
            case let (preview?, nil): return preview
            case let (nil, thumbnail?): return thumbnail
            case (nil, nil): return nil
            }
        }
    }

    /// Whether a preview of the photo as it looks now is kept, so it needn't be fetched.
    public func hasPreview(for asset: PhotoAsset) -> Bool {
        state.withLock { $0.previews.entry(for: asset) != nil }
    }

    /// Forgets a photo, e.g. when its edit is about to change.
    public func remove(_ id: String) {
        state.withLock { state in
            state.thumbnails.remove(id)
            state.previews.remove(id)
        }
    }

    /// Forgets everything, e.g. on a memory warning or a library switch.
    public func removeAll() {
        state.withLock { state in
            state.thumbnails = Tier(limit: state.thumbnails.limit)
            state.previews = Tier(limit: state.previews.limit)
        }
    }

    /// Which photos to fetch ahead around the one at `index` of `count`: the next
    /// in the direction of travel first, then the one behind, then one further on.
    public static func neighbors(of index: Int, count: Int, direction: Int) -> [Int] {
        let step = direction < 0 ? -1 : 1
        return [index + step, index - step, index + 2 * step].filter { $0 >= 0 && $0 < count }
    }

    private static func longEdge(_ image: CGImage) -> Int { max(image.width, image.height) }

    /// Whether the image has the photo's proportions, either way up. A photo whose
    /// size the library doesn't give passes.
    static func hasShape(of asset: PhotoAsset, _ image: CGImage) -> Bool {
        guard asset.pixelWidth > 0, asset.pixelHeight > 0, image.width > 0, image.height > 0 else { return true }
        let photo = Double(max(asset.pixelWidth, asset.pixelHeight)) / Double(min(asset.pixelWidth, asset.pixelHeight))
        let tile = Double(longEdge(image)) / Double(min(image.width, image.height))
        return abs(photo - tile) <= 0.03 * photo
    }
}

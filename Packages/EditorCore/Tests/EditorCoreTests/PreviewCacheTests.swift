import CoreGraphics
import Foundation
import Testing
@testable import EditorCore

@Suite struct PreviewCacheTests {
    private func image(_ width: Int, _ height: Int) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    private func asset(_ id: String, edited: Date? = nil) -> PhotoAsset {
        PhotoAsset(id: id, modificationDate: edited, hasAdjustments: edited != nil)
    }

    @Test func keepsTheSharpestRendition() {
        let cache = PreviewCache()
        let photo = asset("a")
        #expect(cache.image(for: photo) == nil)
        cache.noteThumbnail(image(150, 100), for: photo)
        #expect(cache.image(for: photo)?.width == 150)
        cache.insertPreview(image(1600, 1067), for: photo)
        #expect(cache.image(for: photo)?.width == 1600)
        #expect(cache.hasPreview(for: photo))
    }

    @Test func aSmallerTileDoesNotReplaceALargerOne() {
        let cache = PreviewCache()
        let photo = asset("a")
        cache.noteThumbnail(image(600, 400), for: photo)
        cache.noteThumbnail(image(150, 100), for: photo)
        #expect(cache.image(for: photo)?.width == 600)
    }

    @Test func anEditedPhotoNeverShowsItsOldLook() {
        let cache = PreviewCache()
        cache.noteThumbnail(image(150, 100), for: asset("a"))
        cache.insertPreview(image(1600, 1067), for: asset("a"))
        let edited = asset("a", edited: Date(timeIntervalSinceReferenceDate: 1000))
        #expect(cache.image(for: edited) == nil)
        #expect(!cache.hasPreview(for: edited))
        // A tile of the new look replaces the old one, even if smaller.
        cache.noteThumbnail(image(100, 66), for: edited)
        #expect(cache.image(for: edited)?.width == 100)
    }

    @Test func dropsTheLeastRecentlyUsedPastItsBudget() {
        let bytes = image(100, 100).bytesPerRow * 100
        let cache = PreviewCache(thumbnailBytes: bytes * 2, previewBytes: bytes * 2)
        cache.insertPreview(image(100, 100), for: asset("a"))
        cache.insertPreview(image(100, 100), for: asset("b"))
        _ = cache.image(for: asset("a"))  // a is now the most recently used
        cache.insertPreview(image(100, 100), for: asset("c"))
        #expect(cache.hasPreview(for: asset("a")))
        #expect(!cache.hasPreview(for: asset("b")))
        #expect(cache.hasPreview(for: asset("c")))
    }

    @Test func anImageOverTheBudgetIsNotKept() {
        let cache = PreviewCache(thumbnailBytes: 1000, previewBytes: 1000)
        cache.insertPreview(image(100, 100), for: asset("a"))
        #expect(!cache.hasPreview(for: asset("a")))
    }

    @Test func aTileCutToAnotherShapeIsNotKept() {
        let cache = PreviewCache()
        let photo = PhotoAsset(id: "a", pixelWidth: 9504, pixelHeight: 6336)
        cache.noteThumbnail(image(200, 200), for: photo)
        #expect(cache.image(for: photo) == nil)
        cache.noteThumbnail(image(300, 200), for: photo)
        #expect(cache.image(for: photo)?.width == 300)
        let portrait = PhotoAsset(id: "b", pixelWidth: 6336, pixelHeight: 9504)
        cache.noteThumbnail(image(133, 200), for: portrait)
        #expect(cache.image(for: portrait)?.height == 200)
    }

    @Test func removing() {
        let cache = PreviewCache()
        cache.noteThumbnail(image(150, 100), for: asset("a"))
        cache.insertPreview(image(1600, 1067), for: asset("b"))
        cache.remove("a")
        #expect(cache.image(for: asset("a")) == nil)
        #expect(cache.hasPreview(for: asset("b")))
        cache.removeAll()
        #expect(cache.image(for: asset("b")) == nil)
    }

    @Test func neighborsFollowTheDirectionOfTravel() {
        #expect(PreviewCache.neighbors(of: 5, count: 10, direction: 1) == [6, 4, 7])
        #expect(PreviewCache.neighbors(of: 5, count: 10, direction: -1) == [4, 6, 3])
        #expect(PreviewCache.neighbors(of: 0, count: 10, direction: -1) == [1])
        #expect(PreviewCache.neighbors(of: 9, count: 10, direction: 1) == [8])
        #expect(PreviewCache.neighbors(of: 0, count: 1, direction: 1) == [])
    }
}

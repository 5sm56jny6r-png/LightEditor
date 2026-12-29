import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import EditorCore

/// Detail on JPEG, HEIC and other non-RAW files.
@Suite struct BitmapDetailTests {
    /// A 1024 px PNG of fine, random texture.
    static func texturedFile() throws -> URL {
        let side = 1024
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let v = UInt8.random(in: 70...180, using: &generator)
            bytes[i] = v; bytes[i + 1] = v; bytes[i + 2] = v; bytes[i + 3] = 255
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let url = FileManager.default.temporaryDirectory.appending(path: "texture-\(UUID().uuidString).png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    /// The mean difference between each pixel and its four neighbors' average.
    static func pixelContrast(_ image: CIImage) -> Double {
        let e = image.extent.integral
        let width = Int(e.width), height = Int(e.height)
        var px = [Float](repeating: 0, count: width * height * 4)
        px.withUnsafeMutableBytes { RenderContext.shared.render(image, toBitmap: $0.baseAddress!, rowBytes: width * 16, bounds: e, format: .RGBAf, colorSpace: nil) }
        func g(_ x: Int, _ y: Int) -> Double { Double(px[(y * width + x) * 4 + 1]) }
        var total = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) { total += abs(g(x, y) - (g(x - 1, y) + g(x + 1, y) + g(x, y - 1) + g(x, y + 1)) / 4) }
        }
        return total / Double((width - 2) * (height - 2))
    }

    /// A preview sharpens as much as the export does, seen at the same size: Detail
    /// runs at the file's own resolution before the preview is shrunk.
    @Test func previewSharpensLikeTheExport() async throws {
        let url = try Self.texturedFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let decoder = RawDecoder(cache: DecodeCache(directory: nil))
        let stage = RawStageParams(decoderVersion: DecoderPin.none.version, sharpness: 100)
        let (preview, _) = try await decoder.lazyImage(PhotoSource(url: url), rawStage: stage, longEdge: 256)
        let (full, _) = try await decoder.lazyImage(PhotoSource(url: url), rawStage: stage, longEdge: nil)
        let shrunk = full.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: 0.25, kCIInputAspectRatioKey: 1])
        let ratio = Self.pixelContrast(preview) / Self.pixelContrast(shrunk)
        #expect(abs(ratio - 1) < 0.1, "the preview's detail is \(ratio)× the export's")
    }
}

import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import SeasoningManager

@MainActor
struct ProductDisplayImageTests {
    private func imageData(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: width, height: height)
        return try #require(
            UIGraphicsImageRenderer(size: size, format: format).image { context in
                context.fill(CGRect(origin: .zero, size: size))
            }.pngData())
    }

    @Test func thumbnailFillsItsShortEdgeAtDisplayScale() async throws {
        let data = try imageData(width: 800, height: 400)
        let request = try #require(ProductImageRequest(data: data, style: .thumbnail, availableWidth: 0, scale: 2))
        let image = try #require(await ProductDisplayImageDecoder.shared.decode(request))
        #expect(image.width == 256)
        #expect(image.height == 128)
    }

    @Test(arguments: [(800, 400, 640, 320), (400, 800, 240, 480)])
    func detailFitsBothWidthAndHeight(width: Int, height: Int, targetWidth: Int, targetHeight: Int) async throws {
        let data = try imageData(width: width, height: height)
        let request = try #require(ProductImageRequest(data: data, style: .detail, availableWidth: 320, scale: 2))
        let image = try #require(await ProductDisplayImageDecoder.shared.decode(request))
        #expect(image.width == targetWidth)
        #expect(image.height == targetHeight)
    }

    @Test func rotatedJPEGFitsTheDetailHeightAfterApplyingItsOrientation() async throws {
        let data = try imageData(width: 800, height: 400)
        let pixels = try #require(UIImage(data: data)?.cgImage)
        let jpeg = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(jpeg as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, pixels, [kCGImagePropertyOrientation: 6] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))

        // 格納時は横長。90度回すと縦長になり、表示の上限240ptが縦方向に効く。
        let request = try #require(
            ProductImageRequest(data: jpeg as Data, style: .detail, availableWidth: 320, scale: 1))
        let image = try #require(await ProductDisplayImageDecoder.shared.decode(request))
        #expect(image.width == 120)
        #expect(image.height == 240)
    }

    @Test func missingCorruptAndReplacedPhotosShowOnlyTheCurrentResult() async throws {
        let data = try imageData(width: 80, height: 40)
        let first = try #require(ProductImageRequest(data: data, style: .detail, availableWidth: 320, scale: 1))
        let loaded = LoadedProductImage(request: first, image: await ProductDisplayImageDecoder.shared.decode(first))
        let corrupt = try #require(
            ProductImageRequest(data: Data([0, 1]), style: .detail, availableWidth: 320, scale: 1))
        let smaller = ProductImageRequest(data: data, style: .detail, availableWidth: 160, scale: 1)
        let missing = ProductImageRequest(data: nil, style: .detail, availableWidth: 320, scale: 1)

        #expect(loaded.image(for: first) != nil)
        #expect(loaded.image(for: corrupt) == nil)
        #expect(loaded.image(for: smaller) == nil)
        #expect(missing == nil)
        #expect(loaded.image(for: missing) == nil)
        #expect(await ProductDisplayImageDecoder.shared.decode(corrupt) == nil)
    }
}

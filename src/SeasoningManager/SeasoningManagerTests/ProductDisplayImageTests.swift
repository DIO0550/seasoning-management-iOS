import CoreImage
import Foundation
import ImageIO
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import SeasoningManager

@MainActor
struct ProductDisplayImageTests {
    private func imageData(width: Int, height: Int, color: UIColor = .black) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: width, height: height)
        return try #require(
            UIGraphicsImageRenderer(size: size, format: format).image { context in
                color.setFill()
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

    @Observable fileprivate final class Photo {
        var data: Data
        init(data: Data) {
            self.data = data
        }
    }

    private struct PhotoHost: View {
        let photo: Photo
        var body: some View {
            ProductDisplayImage(data: photo.data, style: .detail)
                .frame(width: 100, height: 100)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
        }
    }

    @Test func replacingPhotoInTheSameDetailDisplaysTheSecondColor() async throws {
        let photo = Photo(data: try imageData(width: 80, height: 80, color: .red))
        let blue = try imageData(width: 80, height: 80, color: .blue)
        let host = UIHostingController(rootView: PhotoHost(photo: photo))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        let view = try #require(host.view)
        let samplingContext = CIContext()

        // 実際に描画された赤を確認してから、同じView・同じ幅でデータだけを変更する。
        let displaysRed = await waitForCenterColor(in: view, context: samplingContext) { $0 > 200 && $1 < 50 }
        try #require(displaysRed)
        photo.data = blue
        let displaysBlue = await waitForCenterColor(in: view, context: samplingContext) { $0 < 50 && $1 > 200 }
        #expect(displaysBlue)
    }

    private func waitForCenterColor(
        in view: UIView, context: CIContext, matches: (UInt8, UInt8) -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format)
        while ContinuousClock.now < deadline {
            view.layoutIfNeeded()
            let center = renderer.image { _ in
                let rect = view.bounds.offsetBy(dx: -view.bounds.midX, dy: -view.bounds.midY)
                view.drawHierarchy(in: rect, afterScreenUpdates: true)
            }
            if let image = CIImage(image: center) {
                var rgba = [UInt8](repeating: 0, count: 4)
                context.render(
                    image, toBitmap: &rgba, rowBytes: 4, bounds: image.extent,
                    format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
                if matches(rgba[0], rgba[2]) {
                    return true
                }
            }
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                return false
            }
        }
        return false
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

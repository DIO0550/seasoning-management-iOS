import CoreGraphics
import Foundation
import ImageIO

nonisolated struct ProductImageRequest: Equatable, Sendable {
    nonisolated enum Style: Sendable {
        case thumbnail
        case detail

        static let thumbnailSide: CGFloat = 64
        static let detailMaxHeight: CGFloat = 240
    }

    let data: Data
    let style: Style
    let pixels: CGSize

    init?(data: Data?, style: Style, availableWidth: CGFloat, scale: CGFloat) {
        guard let data else {
            return nil
        }
        let width = style == .thumbnail ? Style.thumbnailSide : availableWidth
        let height = style == .thumbnail ? Style.thumbnailSide : Style.detailMaxHeight
        guard width > 0, scale > 0 else {
            return nil
        }
        self.data = data
        self.style = style
        pixels = CGSize(width: ceil(width * scale), height: ceil(height * scale))
    }
}

actor ProductDisplayImageDecoder {
    static let shared = ProductDisplayImageDecoder()

    func decode(_ request: ProductImageRequest) -> CGImage? {
        let metadata = [kCGImageSourceShouldCache: false] as CFDictionary
        guard !Task.isCancelled,
            let source = CGImageSourceCreateWithData(request.data as CFData, metadata),
            CGImageSourceGetCount(source) > 0
        else {
            return nil
        }

        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, index, metadata) as? [CFString: Any],
            let width = info[kCGImagePropertyPixelWidth] as? Int,
            let height = info[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else {
            return nil
        }

        // EXIF 5〜8 は表示時に幅と高さが入れ替わる。
        let rotates = (5...8).contains(info[kCGImagePropertyOrientation] as? Int ?? 1)
        let displayedWidth = CGFloat(rotates ? height : width)
        let displayedHeight = CGFloat(rotates ? width : height)
        let xScale = request.pixels.width / displayedWidth
        let yScale = request.pixels.height / displayedHeight
        var factor = min(xScale, yScale)
        if request.style == .thumbnail {
            // 正方形を埋める短辺まで縮める。極端な縦横比では中間画像を最大約4 MiBに抑える。
            let memoryLimit = sqrt(1_048_576 / (displayedWidth * displayedHeight))
            factor = min(max(xScale, yScale), memoryLimit)
        }
        let longestSide = max(displayedWidth, displayedHeight) * min(1, factor)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(ceil(longestSide))),
        ]
        guard !Task.isCancelled,
            let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
            CGImageSourceGetStatusAtIndex(source, index) == .statusComplete
        else {
            return nil
        }
        return image
    }
}

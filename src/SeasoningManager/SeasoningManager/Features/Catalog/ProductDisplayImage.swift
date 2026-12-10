import CoreGraphics
import Foundation
import SwiftUI

/// 一覧の正方形サムネイルと、商品・履歴詳細の画像を表示する。
struct ProductDisplayImage: View {
    let data: Data?
    let style: ProductImageRequest.Style
    @Environment(\.displayScale) private var scale
    @State private var availableWidth: CGFloat = 0
    @State private var loaded: LoadedProductImage?

    var body: some View {
        let request = ProductImageRequest(data: data, style: style, availableWidth: availableWidth, scale: scale)
        let image = loaded?.image(for: request)

        Group {
            switch style {
            case .thumbnail:
                thumbnail(image)
            case .detail:
                detail(image)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        availableWidth = $0
                    }
            }
        }
        .task(id: request) {
            guard let request else {
                loaded = nil
                return
            }
            guard loaded?.request != request else {
                return
            }

            let image = await ProductDisplayImageDecoder.shared.decode(request)
            guard !Task.isCancelled else {
                return
            }
            loaded = LoadedProductImage(request: request, image: image)
        }
    }

    private func thumbnail(_ image: CGImage?) -> some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: ProductImageRequest.Style.thumbnailSide, height: ProductImageRequest.Style.thumbnailSide)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    @ViewBuilder private func detail(_ image: CGImage?) -> some View {
        if let image {
            Image(image, scale: 1, label: Text("商品画像"))
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: ProductImageRequest.Style.detailMaxHeight)
        } else {
            Label("画像なし", systemImage: "photo")
                .foregroundStyle(.secondary)
        }
    }
}

struct LoadedProductImage {
    let request: ProductImageRequest
    let image: CGImage?

    /// 行の再利用やサイズ変更から次の変換が終わるまでは、前の結果を表示しない。
    func image(for current: ProductImageRequest?) -> CGImage? {
        current == request ? image : nil
    }
}

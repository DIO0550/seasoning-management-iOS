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

        Group {
            switch style {
            case .thumbnail:
                thumbnail(loaded?.image(for: request))
            case .detail:
                detail(for: request)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: {
                        availableWidth = $0
                    }
            }
        }
        .task(id: request) {
            guard !Task.isCancelled else {
                return
            }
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

    @ViewBuilder private func detail(for request: ProductImageRequest?) -> some View {
        if let image = loaded?.image(for: request) {
            Image(image, scale: 1, label: Text("商品画像"))
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: ProductImageRequest.Style.detailMaxHeight)
        } else if data != nil && (request == nil || loaded?.request != request) {
            // 詳細の幅が決まる前と、現在の写真を変換中の間は画像なしと区別する。
            ProgressView("商品画像を読み込み中")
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

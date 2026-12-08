import PhotosUI
import SwiftUI

struct ProductPhotoPicker: View {
    @Bindable var photo: ProductPhotoState
    let imageData: Data?

    @State private var preview: UIImage?

    var body: some View {
        Section {
            if let preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 240)
                    .accessibilityLabel("商品画像")
                    .accessibilityIdentifier("product-form-photo-preview")
            } else {
                Label(imageData == nil ? "画像なし" : "画像を表示できません", systemImage: "photo")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("product-form-photo-placeholder")
            }

            PhotosPicker(selection: $photo.selection, matching: .images) {
                Label(imageData == nil ? "写真を追加" : "写真を差し替え", systemImage: "photo.on.rectangle")
            }
            .accessibilityHint("写真ライブラリから商品の画像を1枚選びます。写真は任意です。")
            .accessibilityIdentifier("product-form-photo-select")

            if imageData != nil || photo.isLoading {
                Button("写真を削除", role: .destructive, action: photo.remove)
                    .accessibilityHint("保存すると商品の画像が未設定になります。")
                    .accessibilityIdentifier("product-form-photo-remove")
            }

            if photo.isLoading {
                ProgressView("写真を読み込み中")
                    .accessibilityIdentifier("product-form-photo-loading")
            }

            if let message = photo.error?.message {
                Text(message)
                    .foregroundStyle(.red)
                    .accessibilityLabel("写真のエラー、\(message)")
                    .accessibilityIdentifier("product-form-photo-error")
            }
        } header: {
            Text("画像")
        } footer: {
            Text("写真は任意です。保存するまで商品には反映されません。")
        }
        .task(id: imageData) {
            guard let imageData else {
                preview = nil
                return
            }

            let image = await ProductPhotoLoader().preview(for: imageData)
            guard !Task.isCancelled else {
                return
            }

            preview = image
        }
    }
}

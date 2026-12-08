import Foundation
import Observation
import PhotosUI
import SwiftUI

/// 取り込みはフォームごとに1件。保存するまでは、成功した選択と削除だけを下書きに保持する。
@MainActor
@Observable
final class ProductPhotoState {
    private enum Change {
        case unchanged
        case replaced(Data)
        case removed
    }

    private let load: @MainActor (PhotosPickerItem) async -> Result<Data, ProductPhotoError>
    private var change = Change.unchanged
    private(set) var loadingTask: Task<Void, Never>?
    private(set) var error: ProductPhotoError?

    init(
        load: @escaping @MainActor (PhotosPickerItem) async -> Result<Data, ProductPhotoError> = ProductPhotoLoader.load
    ) {
        self.load = load
    }

    var isLoading: Bool {
        loadingTask != nil
    }

    /// 選択をイベントとして受け取り、次回は同じ写真も選び直せるようピッカーを常に未選択に戻す。
    var selection: PhotosPickerItem? {
        get { nil }
        set {
            guard let item = newValue else {
                return
            }

            cancelLoading()
            loadingTask = Task {
                let result = await load(item)
                guard !Task.isCancelled else {
                    return
                }

                loadingTask = nil
                switch result {
                case .success(let data):
                    change = .replaced(data)
                case .failure(.cancelled):
                    break
                case .failure(let failure):
                    error = failure
                }
            }
        }
    }

    func image(original: Data?) -> Data? {
        switch change {
        case .unchanged:
            return original
        case .replaced(let data):
            return data
        case .removed:
            return nil
        }
    }

    func remove() {
        cancelLoading()
        change = .removed
    }

    func cancelLoading() {
        loadingTask?.cancel()
        loadingTask = nil
        error = nil
    }
}

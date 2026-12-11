import Foundation

@MainActor
struct ScanSourceState<Photo, Image> {
    enum Phase: Equatable {
        case choosingSource
        case requestingCameraAccess
        case showingCamera
        case loadingPhoto(UUID)
        case finished
    }

    struct PhotoRequest {
        let id: UUID
        let photo: Photo
    }

    enum Completion {
        case image(Image)
        case cancelled
    }

    private(set) var phase: Phase = .choosingSource

    var isLoadingPhoto: Bool {
        if case .loadingPhoto = phase {
            return true
        }
        return false
    }

    mutating func beginPhotoRequest(selection: Photo?, isPickerPresented: Bool) -> PhotoRequest? {
        // 選択とピッカーの終了はどちらが先に通知されてもよい。
        guard phase == .choosingSource, !isPickerPresented, let selection else {
            return nil
        }

        let request = PhotoRequest(id: UUID(), photo: selection)
        phase = .loadingPhoto(request.id)
        return request
    }

    func isCurrentPhotoRequest(_ id: UUID) -> Bool {
        phase == .loadingPhoto(id)
    }

    mutating func finishPhotoRequest(_ id: UUID, image: Image) -> Completion? {
        guard isCurrentPhotoRequest(id) else {
            return nil
        }
        return finish(with: image)
    }

    mutating func failPhotoRequest(_ id: UUID) -> Bool {
        guard isCurrentPhotoRequest(id) else {
            return false
        }
        phase = .choosingSource
        return true
    }

    mutating func requestCameraAccess() {
        guard phase == .choosingSource else {
            return
        }
        phase = .requestingCameraAccess
    }

    mutating func presentCamera() -> Bool {
        guard phase == .choosingSource || phase == .requestingCameraAccess else {
            return false
        }
        phase = .showingCamera
        return true
    }

    mutating func returnFromCamera() {
        guard phase == .requestingCameraAccess || phase == .showingCamera else {
            return
        }
        phase = .choosingSource
    }

    mutating func finishCamera(with image: Image) -> Completion? {
        guard phase == .showingCamera else {
            return nil
        }
        return finish(with: image)
    }

    mutating func abandonPendingWork() {
        // カメラの全画面表示でも元の画面は消えるため、撮影の状態には触れない。
        guard isLoadingPhoto || phase == .requestingCameraAccess else {
            return
        }
        phase = .choosingSource
    }

    mutating func cancel() -> Completion? {
        guard phase != .finished else {
            return nil
        }
        phase = .finished
        return .cancelled
    }

    private mutating func finish(with image: Image) -> Completion {
        phase = .finished
        return .image(image)
    }
}

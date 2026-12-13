import Foundation
import Observation

enum ScanCameraAccessFailure: Error {
    case unavailable
    case denied
    case restricted
    case cancelled
}

enum ScanCameraCaptureOutcome<Image> {
    case captured(Image)
    case cancelled
    case unavailable
    case invalidImage
}

enum ScanPhotoImportFailure: Error {
    case invalidImage
    case tooLarge
    case loading(any Error)
    case cancelled
}

@MainActor
@Observable
final class ScanSourceCoordinator<Photo, Image> {
    typealias Completion = ScanSourceState<Photo, Image>.Completion

    var isPhotoPickerPresented = false
    var selectedPhoto: Photo?
    var isCameraPresented = false
    private(set) var message: String?

    private var state = ScanSourceState<Photo, Image>()
    private var completion: Completion?
    @ObservationIgnored private var pendingTask: Task<Void, Never>?
    @ObservationIgnored private var cameraOutcome: ScanCameraCaptureOutcome<Image>?

    private let authorizeCamera: @MainActor () async -> Result<Void, ScanCameraAccessFailure>
    private let importPhoto: @MainActor (Photo) async -> Result<Image, ScanPhotoImportFailure>

    init(
        authorizeCamera: @escaping @MainActor () async -> Result<Void, ScanCameraAccessFailure>,
        importPhoto: @escaping @MainActor (Photo) async -> Result<Image, ScanPhotoImportFailure>
    ) {
        self.authorizeCamera = authorizeCamera
        self.importPhoto = importPhoto
    }

    var canChooseSource: Bool {
        state.phase == .choosingSource && !isPhotoPickerPresented && selectedPhoto == nil
    }

    var isLoadingPhoto: Bool { state.isLoadingPhoto }
    var isFinished: Bool { state.phase == .finished }
    var hasCompletion: Bool { completion != nil }

    @discardableResult
    func startCamera() -> Task<Void, Never>? {
        guard canChooseSource else {
            return nil
        }

        message = nil
        state.requestCameraAccess()
        let task = Task { [weak self, authorizeCamera] in
            guard !Task.isCancelled else {
                return
            }

            let result = await authorizeCamera()
            guard !Task.isCancelled else {
                return
            }

            self?.completeCameraAccess(result)
        }
        pendingTask = task
        return task
    }

    private func completeCameraAccess(_ result: Result<Void, ScanCameraAccessFailure>) {
        guard state.phase == .requestingCameraAccess else {
            return
        }

        pendingTask = nil
        switch result {
        case .success:
            if state.presentCamera() {
                isCameraPresented = true
            }
        case .failure(.unavailable):
            showCameraUnavailable()
        case .failure(.denied):
            showCameraFallback("カメラの使用が許可されていません。")
        case .failure(.restricted):
            showCameraFallback("カメラの使用が制限されています。")
        case .failure(.cancelled):
            state.returnFromCamera()
        }
    }

    func receiveCameraOutcome(_ outcome: ScanCameraCaptureOutcome<Image>) {
        guard state.phase == .showingCamera, isCameraPresented else {
            return
        }

        cameraOutcome = outcome
        isCameraPresented = false
    }

    func cameraDidDismiss() {
        guard state.phase == .showingCamera else {
            return
        }

        let outcome = cameraOutcome
        cameraOutcome = nil
        switch outcome {
        case .captured(let image):
            completion = state.finishCamera(with: image)
        case .unavailable:
            showCameraUnavailable()
        case .invalidImage:
            state.returnFromCamera()
            message = "撮影した画像を読み込めませんでした。撮り直すか、別の写真を選んでください。"
        case .cancelled, nil:
            state.returnFromCamera()
        }
    }

    private func showCameraUnavailable() {
        showCameraFallback("この端末ではカメラを利用できません。")
    }

    private func showCameraFallback(_ explanation: String) {
        message = "\(explanation) 写真を選ぶか、手入力に戻ってください。"
        state.returnFromCamera()
    }

    func presentPhotoPicker() {
        guard canChooseSource else {
            return
        }

        isPhotoPickerPresented = true
    }

    @discardableResult
    func photoPickerDidChange() -> Task<Void, Never>? {
        guard let request = state.beginPhotoRequest(selection: selectedPhoto, isPickerPresented: isPhotoPickerPresented)
        else {
            return nil
        }

        selectedPhoto = nil
        message = nil
        let task = Task { [weak self, importPhoto] in
            guard !Task.isCancelled else {
                return
            }

            let result = await importPhoto(request.photo)
            guard !Task.isCancelled else {
                return
            }

            self?.completePhotoRequest(request.id, result: result)
        }
        pendingTask = task
        return task
    }

    private func completePhotoRequest(_ id: UUID, result: Result<Image, ScanPhotoImportFailure>) {
        guard state.isCurrentPhotoRequest(id) else {
            return
        }

        pendingTask = nil
        switch result {
        case .success(let image):
            completion = state.finishPhotoRequest(id, image: image)
        case .failure(let error):
            guard state.failPhotoRequest(id) else {
                return
            }

            switch error {
            case .tooLarge:
                showPhotoFallback("写真の容量または画素数が大きすぎます。")
            case .invalidImage, .loading:
                showPhotoFallback("写真を読み込めませんでした。")
            case .cancelled:
                break
            }
        }
    }

    private func showPhotoFallback(_ explanation: String) {
        message = "\(explanation) 別の写真を選ぶか、手入力に戻ってください。"
    }

    func abandonPendingWork() {
        state.abandonPendingWork()
        pendingTask?.cancel()
        pendingTask = nil
    }

    func cancel() -> Completion? {
        guard let completion = state.cancel() else {
            return nil
        }

        abandonPendingWork()
        isPhotoPickerPresented = false
        selectedPhoto = nil
        isCameraPresented = false
        cameraOutcome = nil
        return completion
    }

    func takeCompletion() -> Completion? {
        guard let completion else {
            return nil
        }

        self.completion = nil
        return completion
    }
}

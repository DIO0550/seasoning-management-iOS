import AVFoundation
import CoreFoundation
import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
struct ScanSourceView: View {
    private typealias SourceState = ScanSourceState<PhotosPickerItem, UIImage>

    private static let cameraUnavailable = "この端末ではカメラを利用できません。"

    @State private var state = SourceState()
    @State private var message: String?
    @State private var pendingTask: Task<Void, Never>?
    @State private var isPhotoPickerPresented = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isCameraPresented = false
    @State private var cameraOutcome: ScanCameraCapture.Outcome?

    private let onImageSelected: @MainActor (UIImage) -> Void
    private let onCancel: @MainActor () -> Void

    init(
        onImageSelected: @escaping @MainActor (UIImage) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.onImageSelected = onImageSelected
        self.onCancel = onCancel
    }

    private var canChooseSource: Bool {
        state.phase == .choosingSource && !isPhotoPickerPresented && selectedPhoto == nil
    }

    var body: some View {
        Form {
            Section {
                Button("カメラで撮影", systemImage: "camera", action: startCamera)
                    .disabled(!canChooseSource)

                Button("写真を選ぶ", systemImage: "photo", action: presentPhotoPicker)
                    .disabled(!canChooseSource)
            } header: {
                Text("読み取りに使う画像")
            } footer: {
                Text("読み取りたい文字が画像の枠内に収まり、はっきり写るようにしてください。")
            }

            if state.isLoadingPhoto {
                ProgressView("写真を読み込み中")
            }

            if let message {
                Text(message)
            }

            Button("手入力に戻る", role: .cancel, action: cancel)
                .disabled(state.phase == .finished)
        }
        .navigationTitle("読み取り画像を選ぶ")
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $selectedPhoto, matching: .images)
        .onChange(of: selectedPhoto) { _, _ in loadSelectedPhoto() }
        .onChange(of: isPhotoPickerPresented) { _, _ in loadSelectedPhoto() }
        .fullScreenCover(isPresented: $isCameraPresented, onDismiss: cameraDidDismiss) {
            ScanCameraCapture(onOutcome: receiveCameraOutcome)
                .ignoresSafeArea()
        }
        .onDisappear(perform: stopPendingWork)
    }

    private func startCamera() {
        guard canChooseSource else {
            return
        }

        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            showCameraFallback(Self.cameraUnavailable)
            return
        }

        message = nil
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            presentCamera()
        case .notDetermined:
            requestCameraAccess()
        case .denied:
            showCameraFallback("カメラの使用が許可されていません。")
        case .restricted:
            showCameraFallback("カメラの使用が制限されています。")
        @unknown default:
            showCameraFallback(Self.cameraUnavailable)
        }
    }

    private func requestCameraAccess() {
        state.requestCameraAccess()
        pendingTask = Task {
            guard !Task.isCancelled else {
                return
            }

            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard !Task.isCancelled else {
                return
            }

            pendingTask = nil
            guard granted else {
                showCameraFallback("カメラの使用が許可されていません。")
                return
            }

            presentCamera()
        }
    }

    private func presentCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            showCameraFallback(Self.cameraUnavailable)
            return
        }

        guard state.presentCamera() else {
            return
        }
        isCameraPresented = true
    }

    private func receiveCameraOutcome(_ outcome: ScanCameraCapture.Outcome) {
        guard state.phase == .showingCamera, isCameraPresented else {
            return
        }

        cameraOutcome = outcome
        isCameraPresented = false
    }

    private func cameraDidDismiss() {
        guard state.phase == .showingCamera else {
            return
        }

        let outcome = cameraOutcome
        cameraOutcome = nil
        switch outcome {
        case .captured(let image):
            deliver(state.finishCamera(with: image))
        case .unavailable:
            showCameraFallback(Self.cameraUnavailable)
        case .invalidImage:
            state.returnFromCamera()
            message = "撮影した画像を読み込めませんでした。撮り直すか、別の写真を選んでください。"
        case .cancelled, nil:
            state.returnFromCamera()
        }
    }

    private func showCameraFallback(_ explanation: String) {
        message = "\(explanation) 写真を選ぶか、手入力に戻ってください。"
        state.returnFromCamera()
    }

    private func presentPhotoPicker() {
        guard canChooseSource else {
            return
        }

        isPhotoPickerPresented = true
    }

    private func loadSelectedPhoto() {
        guard let request = state.beginPhotoRequest(selection: selectedPhoto, isPickerPresented: isPhotoPickerPresented)
        else {
            return
        }

        selectedPhoto = nil
        message = nil
        pendingTask = Task {
            do {
                try Task.checkCancellation()
                let importedPhoto = try await request.photo.loadTransferable(type: ScanPhotoFile.self)
                guard !Task.isCancelled, state.isCurrentPhotoRequest(request.id) else {
                    return
                }

                guard let importedPhoto, let image = UIImage(data: importedPhoto.data) else {
                    showPhotoLoadFailure(requestID: request.id)
                    return
                }

                pendingTask = nil
                deliver(state.finishPhotoRequest(request.id, image: image))
            } catch {
                showPhotoLoadFailure(requestID: request.id, reason: error as? ScanPhotoFile.ImportError)
            }
        }
    }

    private func showPhotoLoadFailure(requestID: UUID, reason: ScanPhotoFile.ImportError? = nil) {
        guard !Task.isCancelled, state.failPhotoRequest(requestID) else {
            return
        }

        pendingTask = nil
        let explanation = reason == .tooLarge ? "写真の容量または画素数が大きすぎます。" : "写真を読み込めませんでした。"
        message = "\(explanation) 別の写真を選ぶか、手入力に戻ってください。"
    }

    private func stopPendingWork() {
        state.abandonPendingWork()
        pendingTask?.cancel()
        pendingTask = nil
    }

    private func cancel() {
        guard let completion = state.cancel() else {
            return
        }

        stopPendingWork()
        deliver(completion)
    }

    private func deliver(_ completion: SourceState.Completion?) {
        switch completion {
        case .image(let image):
            onImageSelected(image)
        case .cancelled:
            onCancel()
        case nil:
            break
        }
    }
}

private nonisolated struct ScanPhotoFile: Transferable, Sendable {
    enum ImportError: Error {
        case invalidImage
        case tooLarge
    }

    private static let maximumFileSize = 32 * 1024 * 1024
    private static let maximumPixelCount = 50_000_000

    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try Task.checkCancellation()
            // 一時ファイルは取得処理の中でだけ開き、検証済みの画像データだけを返す。
            return try ScanPhotoFile(fileURL: received.file)
        }
    }

    private init(fileURL: URL) throws {
        let values = try fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let fileSize = values.fileSize, fileSize > 0 else {
            throw ImportError.invalidImage
        }
        guard fileSize <= Self.maximumFileSize else {
            throw ImportError.tooLarge
        }

        try Self.validateDimensions(of: fileURL)
        let file = try FileHandle(forReadingFrom: fileURL)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: fileSize + 1), data.count == fileSize else {
            throw ImportError.invalidImage
        }

        self.data = data
    }

    private static func validateDimensions(of fileURL: URL) throws {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options) else {
            throw ImportError.invalidImage
        }

        try validateDimensions(in: source, at: 0, options: options)
        let primaryIndex = CGImageSourceGetPrimaryImageIndex(source)
        if primaryIndex != 0 {
            try validateDimensions(in: source, at: primaryIndex, options: options)
        }
    }

    private static func validateDimensions(in source: CGImageSource, at index: Int, options: CFDictionary) throws {
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [String: Any],
            let width = properties[kCGImagePropertyPixelWidth as String] as? Int, width > 0,
            let height = properties[kCGImagePropertyPixelHeight as String] as? Int, height > 0
        else {
            throw ImportError.invalidImage
        }
        guard width <= maximumPixelCount / height else {
            throw ImportError.tooLarge
        }
    }
}

private struct ScanCameraCapture: UIViewControllerRepresentable {
    enum Outcome {
        case captured(UIImage)
        case cancelled
        case unavailable
        case invalidImage
    }

    let onOutcome: @MainActor (Outcome) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        // 画面を開く直前に、カメラのソースがまだ使えるかを確認する。
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            Task { onOutcome(.unavailable) }
            return UIViewController()
        }

        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onOutcome: onOutcome)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onOutcome: @MainActor (Outcome) -> Void

        init(onOutcome: @escaping @MainActor (Outcome) -> Void) {
            self.onOutcome = onOutcome
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let image = info[.originalImage] as? UIImage else {
                onOutcome(.invalidImage)
                return
            }

            onOutcome(.captured(image))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onOutcome(.cancelled)
        }
    }
}

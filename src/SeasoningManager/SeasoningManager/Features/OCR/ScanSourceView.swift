import AVFoundation
import Foundation
import PhotosUI
import SwiftUI
import UIKit

@MainActor
struct ScanSourceView: View {
    private enum Phase {
        case choosingSource
        case requestingCameraAccess
        case showingCamera
        case loadingPhoto
        case finished
    }

    private static let cameraUnavailable = "この端末ではカメラを利用できません。"

    @State private var phase: Phase = .choosingSource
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
        phase == .choosingSource && !isPhotoPickerPresented && selectedPhoto == nil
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

            if phase == .loadingPhoto {
                ProgressView("写真を読み込み中")
            }

            if let message {
                Text(message)
            }

            Button("手入力に戻る", role: .cancel, action: cancel)
                .disabled(phase == .finished)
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
        phase = .requestingCameraAccess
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

        phase = .showingCamera
        isCameraPresented = true
    }

    private func receiveCameraOutcome(_ outcome: ScanCameraCapture.Outcome) {
        guard phase == .showingCamera, isCameraPresented else {
            return
        }

        cameraOutcome = outcome
        isCameraPresented = false
    }

    private func cameraDidDismiss() {
        guard phase == .showingCamera else {
            return
        }

        let outcome = cameraOutcome
        cameraOutcome = nil
        phase = .choosingSource
        switch outcome {
        case .captured(let image):
            finish(with: image)
        case .unavailable:
            showCameraFallback(Self.cameraUnavailable)
        case .invalidImage:
            message = "撮影した画像を読み込めませんでした。撮り直すか、別の写真を選んでください。"
        case .cancelled, nil:
            break
        }
    }

    private func showCameraFallback(_ explanation: String) {
        message = "\(explanation) 写真を選ぶか、手入力に戻ってください。"
        phase = .choosingSource
    }

    private func presentPhotoPicker() {
        guard canChooseSource else {
            return
        }

        isPhotoPickerPresented = true
    }

    private func loadSelectedPhoto() {
        // 選択とピッカーの終了はどちらが先に通知されてもよい。
        guard phase == .choosingSource, !isPhotoPickerPresented, let photo = selectedPhoto else {
            return
        }

        selectedPhoto = nil
        message = nil
        phase = .loadingPhoto
        pendingTask = Task {
            do {
                try Task.checkCancellation()
                let data = try await photo.loadTransferable(type: Data.self)
                guard !Task.isCancelled else {
                    return
                }

                pendingTask = nil
                guard let data, let image = UIImage(data: data) else {
                    showPhotoLoadFailure()
                    return
                }

                finish(with: image)
            } catch {
                guard !Task.isCancelled else {
                    return
                }

                pendingTask = nil
                showPhotoLoadFailure()
            }
        }
    }

    private func showPhotoLoadFailure() {
        message = "写真を読み込めませんでした。もう一度選ぶか、手入力に戻ってください。"
        phase = .choosingSource
    }

    private func stopPendingWork() {
        // カメラの全画面表示でも元の画面は消えるため、撮影の状態には触れない。
        guard pendingTask != nil else {
            return
        }

        pendingTask?.cancel()
        pendingTask = nil
        phase = .choosingSource
    }

    private func cancel() {
        guard phase != .finished else {
            return
        }

        stopPendingWork()
        phase = .finished
        onCancel()
    }

    private func finish(with image: UIImage) {
        phase = .finished
        onImageSelected(image)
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

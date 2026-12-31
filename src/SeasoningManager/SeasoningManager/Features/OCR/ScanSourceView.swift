import PhotosUI
import SwiftUI
import UIKit

@MainActor
struct ScanSourceView: View {
    enum Source {
        case camera
        case photoLibrary
    }

    private typealias Coordinator = ScanSourceCoordinator<PhotosPickerItem, UIImage>

    @State private var pendingSource: Source?
    @State private var coordinator = Coordinator(
        authorizeCamera: ScanCameraAccess.prepare,
        importPhoto: ScanPhotoImport.load
    )

    private let onImageSelected: @MainActor (UIImage) -> Void
    private let onCancel: @MainActor () -> Void

    init(
        initialSource: Source? = nil,
        onImageSelected: @escaping @MainActor (UIImage) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        _pendingSource = State(initialValue: initialSource)
        self.onImageSelected = onImageSelected
        self.onCancel = onCancel
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        Form {
            Section {
                Button("カメラで撮影", systemImage: "camera") {
                    coordinator.startCamera()
                }
                .disabled(!coordinator.canChooseSource)

                Button("写真を選ぶ", systemImage: "photo", action: coordinator.presentPhotoPicker)
                    .disabled(!coordinator.canChooseSource)
            } header: {
                Text("読み取りに使う画像")
            } footer: {
                Text("読み取りたい文字が画像の枠内に収まり、はっきり写るようにしてください。")
            }

            if coordinator.isLoadingPhoto {
                ProgressView("写真を読み込み中")
            }

            if let message = coordinator.message {
                Text(message)
            }

            Button("手入力に戻る", role: .cancel) {
                deliver(coordinator.cancel())
            }
            .disabled(coordinator.isFinished)
        }
        .navigationTitle("読み取り画像を選ぶ")
        .photosPicker(
            isPresented: $coordinator.isPhotoPickerPresented, selection: $coordinator.selectedPhoto, matching: .images
        )
        .onChange(of: coordinator.selectedPhoto) { _, _ in
            coordinator.photoPickerDidChange()
        }
        .onChange(of: coordinator.isPhotoPickerPresented) { _, _ in
            coordinator.photoPickerDidChange()
        }
        .fullScreenCover(isPresented: $coordinator.isCameraPresented, onDismiss: coordinator.cameraDidDismiss) {
            ScanCameraCapture(onOutcome: coordinator.receiveCameraOutcome)
                .ignoresSafeArea()
        }
        .onChange(of: coordinator.hasCompletion) { _, hasCompletion in
            if hasCompletion {
                deliver(coordinator.takeCompletion())
            }
        }
        .onAppear {
            // 全画面カメラから戻ったときに、もう一度起動しない。
            let source = pendingSource
            pendingSource = nil
            switch source {
            case .camera:
                coordinator.startCamera()
            case .photoLibrary:
                coordinator.presentPhotoPicker()
            case nil:
                break
            }
        }
        .onDisappear(perform: coordinator.abandonPendingWork)
    }

    private func deliver(_ completion: Coordinator.Completion?) {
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

import Foundation
import SwiftUI
import UIKit

struct ScanCameraCapture: UIViewControllerRepresentable {
    typealias Outcome = ScanCameraCaptureOutcome<UIImage>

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

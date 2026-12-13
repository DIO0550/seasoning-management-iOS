import AVFoundation
import UIKit

@MainActor
enum ScanCameraAccess {
    static func prepare() async -> Result<Void, ScanCameraAccessFailure> {
        guard !Task.isCancelled else {
            return .failure(.cancelled)
        }

        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            return .failure(.unavailable)
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard !Task.isCancelled else {
                return .failure(.cancelled)
            }
            guard granted else {
                return .failure(.denied)
            }
        case .denied:
            return .failure(.denied)
        case .restricted:
            return .failure(.restricted)
        @unknown default:
            return .failure(.unavailable)
        }

        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            return .failure(.unavailable)
        }

        return .success(())
    }
}

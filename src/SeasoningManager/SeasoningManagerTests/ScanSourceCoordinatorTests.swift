import Foundation
import Testing

@testable import SeasoningManager

@MainActor
struct ScanSourceCoordinatorTests {
    private typealias Coordinator = ScanSourceCoordinator<String, Int>

    @Test(arguments: [
        (ScanCameraAccessFailure.denied, "許可"),
        (.unavailable, "利用"),
        (.restricted, "制限"),
    ])
    func cameraFailureKeepsPhotoAndManualOptions(
        _ failure: ScanCameraAccessFailure, _ explanation: String
    ) async throws {
        let coordinator = Coordinator(authorizeCamera: { .failure(failure) }, importPhoto: { _ in .success(1) })

        let task = try #require(coordinator.startCamera())
        await task.value

        #expect(!coordinator.isCameraPresented)
        #expect(!coordinator.hasCompletion)
        #expect(coordinator.canChooseSource)
        #expect(coordinator.message?.contains(explanation) == true)
        #expect(coordinator.message?.contains("写真を選ぶか、手入力に戻ってください。") == true)
        coordinator.presentPhotoPicker()
        #expect(coordinator.isPhotoPickerPresented)
        coordinator.selectedPhoto = "ラベル写真"
        expectCancelled(coordinator.cancel())
        #expect(!coordinator.isPhotoPickerPresented)
        #expect(coordinator.selectedPhoto == nil)
    }

    @Test func cameraReturnsOneImageAfterCoverDismissal() async throws {
        let coordinator = Coordinator(authorizeCamera: { .success(()) }, importPhoto: { _ in .success(1) })

        let task = try #require(coordinator.startCamera())
        await task.value
        #expect(coordinator.isCameraPresented)

        coordinator.abandonPendingWork()
        coordinator.receiveCameraOutcome(.captured(42))
        coordinator.receiveCameraOutcome(.captured(99))
        #expect(!coordinator.isCameraPresented)
        #expect(!coordinator.hasCompletion)
        #expect(coordinator.takeCompletion() == nil)

        coordinator.cameraDidDismiss()
        #expect(coordinator.hasCompletion)
        expectImage(42, from: coordinator.takeCompletion())
        coordinator.cameraDidDismiss()
        #expect(!coordinator.hasCompletion)
        #expect(coordinator.takeCompletion() == nil)
    }

    @Test func manualCancelDismissesCameraAndRejectsLateCapture() async throws {
        let coordinator = Coordinator(authorizeCamera: { .success(()) }, importPhoto: { _ in .success(1) })

        let task = try #require(coordinator.startCamera())
        await task.value
        #expect(coordinator.isCameraPresented)

        expectCancelled(coordinator.cancel())
        #expect(!coordinator.isCameraPresented)
        coordinator.receiveCameraOutcome(.captured(42))
        coordinator.cameraDidDismiss()
        #expect(coordinator.takeCompletion() == nil)
        #expect(coordinator.cancel() == nil)
    }

    @Test func manualCancelRejectsLateCameraAuthorization() async throws {
        let permission = DeferredResult<Result<Void, ScanCameraAccessFailure>>()
        let coordinator = Coordinator(authorizeCamera: permission.waitForResult, importPhoto: { _ in .success(1) })
        let task = try #require(coordinator.startCamera())
        await permission.waitForRequest()

        expectCancelled(coordinator.cancel())
        #expect(task.isCancelled)
        #expect(coordinator.cancel() == nil)
        #expect(coordinator.takeCompletion() == nil)

        permission.resolve(.success(()))
        await task.value

        #expect(!coordinator.isCameraPresented)
        #expect(!coordinator.hasCompletion)
        #expect(coordinator.takeCompletion() == nil)
    }

    @Test(arguments: [("ラベル写真", true), (nil, false)] as [(String?, Bool)])
    func photoStartsOnlyOnceInEitherNotificationOrder(_ firstSelection: String?, _ firstPresented: Bool) async throws {
        var importedPhotos: [String] = []
        let coordinator = Coordinator(
            authorizeCamera: { .success(()) },
            importPhoto: { photo in
                importedPhotos.append(photo)
                return .success(42)
            }
        )
        coordinator.presentPhotoPicker()
        coordinator.selectedPhoto = firstSelection
        coordinator.isPhotoPickerPresented = firstPresented

        #expect(coordinator.photoPickerDidChange() == nil)
        #expect(!coordinator.isLoadingPhoto)

        coordinator.selectedPhoto = "ラベル写真"
        coordinator.isPhotoPickerPresented = false
        let task = try #require(coordinator.photoPickerDidChange())
        #expect(coordinator.isLoadingPhoto)
        #expect(coordinator.photoPickerDidChange() == nil)
        await task.value

        #expect(importedPhotos == ["ラベル写真"])
        expectImage(42, from: coordinator.takeCompletion())
        #expect(coordinator.takeCompletion() == nil)
    }

    @Test func manualCancelRejectsLatePhotoImport() async throws {
        let photoLoad = DeferredResult<Result<Int, ScanPhotoImportFailure>>()
        let coordinator = Coordinator(
            authorizeCamera: { .success(()) },
            importPhoto: { _ in await photoLoad.waitForResult() }
        )
        coordinator.presentPhotoPicker()
        coordinator.selectedPhoto = "ラベル写真"
        coordinator.isPhotoPickerPresented = false
        let task = try #require(coordinator.photoPickerDidChange())
        await photoLoad.waitForRequest()

        expectCancelled(coordinator.cancel())
        #expect(task.isCancelled)

        photoLoad.resolve(.success(42))
        await task.value

        #expect(!coordinator.isLoadingPhoto)
        #expect(!coordinator.hasCompletion)
        #expect(coordinator.takeCompletion() == nil)
    }

    private func expectCancelled(_ completion: Coordinator.Completion?) {
        switch completion {
        case .cancelled:
            break
        case .image, nil:
            Issue.record("手入力に戻る操作でキャンセルが返らなかった")
        }
    }

    private func expectImage(_ expected: Int, from completion: Coordinator.Completion?) {
        switch completion {
        case .image(let image):
            #expect(image == expected)
        case .cancelled, nil:
            Issue.record("選択した画像が返らなかった")
        }
    }
}

// キャンセルを無視して遅れて結果を返すシステム API を再現する。
@MainActor
private final class DeferredResult<Value: Sendable> {
    private var requestObserver: CheckedContinuation<Void, Never>?
    private var response: CheckedContinuation<Value, Never>?

    func waitForResult() async -> Value {
        await withCheckedContinuation { continuation in
            response = continuation
            requestObserver?.resume()
            requestObserver = nil
        }
    }

    func waitForRequest() async {
        guard response == nil else {
            return
        }

        await withCheckedContinuation { requestObserver = $0 }
    }

    func resolve(_ value: Value) {
        response?.resume(returning: value)
        response = nil
    }
}

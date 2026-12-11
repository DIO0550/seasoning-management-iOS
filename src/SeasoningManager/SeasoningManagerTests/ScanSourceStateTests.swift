import Testing

@testable import SeasoningManager

@MainActor
struct ScanSourceStateTests {
    private typealias State = ScanSourceState<String, Int>

    @Test(arguments: [("ラベル写真", true), (nil, false)] as [(String?, Bool)])
    func photoStartsAfterSelectionAndDismissalRegardlessOfOrder(
        _ firstSelection: String?, _ initiallyPresented: Bool
    ) throws {
        var state = State()
        #expect(state.beginPhotoRequest(selection: firstSelection, isPickerPresented: initiallyPresented) == nil)

        let started = state.beginPhotoRequest(selection: "ラベル写真", isPickerPresented: false)
        let request = try #require(started)
        #expect(request.photo == "ラベル写真")
        #expect(state.beginPhotoRequest(selection: "ラベル写真", isPickerPresented: false) == nil)

        expectImage(42, from: state.finishPhotoRequest(request.id, image: 42))
        #expect(state.finishPhotoRequest(request.id, image: 99) == nil)
        #expect(state.beginPhotoRequest(selection: "ラベル写真", isPickerPresented: false) == nil)
    }

    @Test func manualCancelCompletesOnceAndRejectsLatePhoto() throws {
        var state = State()
        let started = state.beginPhotoRequest(selection: "ラベル写真", isPickerPresented: false)
        let request = try #require(started)

        switch state.cancel() {
        case .cancelled:
            break
        case .image, nil:
            Issue.record("手入力に戻る操作でキャンセルが返らなかった")
        }

        #expect(state.cancel() == nil)
        #expect(state.finishPhotoRequest(request.id, image: 42) == nil)
        let acceptedLateFailure = state.failPhotoRequest(request.id)
        #expect(!acceptedLateFailure)
        #expect(state.beginPhotoRequest(selection: "別の写真", isPickerPresented: false) == nil)
    }

    @Test func disappearanceDiscardsOldResultsWithoutFinishingThePicker() throws {
        var state = State()
        let started = state.beginPhotoRequest(selection: "最初の写真", isPickerPresented: false)
        let old = try #require(started)
        state.abandonPendingWork()
        #expect(state.finishPhotoRequest(old.id, image: 1) == nil)

        let restarted = state.beginPhotoRequest(selection: "次の写真", isPickerPresented: false)
        let retry = try #require(restarted)
        #expect(state.finishPhotoRequest(old.id, image: 1) == nil)
        let acceptedStaleFailure = state.failPhotoRequest(old.id)
        #expect(!acceptedStaleFailure)
        expectImage(2, from: state.finishPhotoRequest(retry.id, image: 2))
    }

    @Test func failedLoadAllowsReselectingTheSamePhoto() throws {
        var state = State()
        let started = state.beginPhotoRequest(selection: "ラベル写真", isPickerPresented: false)
        let initial = try #require(started)
        let acceptedFailure = state.failPhotoRequest(initial.id)
        #expect(acceptedFailure)

        let restarted = state.beginPhotoRequest(selection: "ラベル写真", isPickerPresented: false)
        let retry = try #require(restarted)
        #expect(state.finishPhotoRequest(initial.id, image: 1) == nil)
        expectImage(2, from: state.finishPhotoRequest(retry.id, image: 2))
    }

    @Test func cameraCoverDoesNotAbandonItsCapture() {
        var state = State()
        let presented = state.presentCamera()
        #expect(presented)

        state.abandonPendingWork()
        expectImage(1, from: state.finishCamera(with: 1))
        #expect(state.finishCamera(with: 2) == nil)
    }

    private func expectImage(_ expected: Int, from completion: State.Completion?) {
        switch completion {
        case .image(let image):
            #expect(image == expected)
        case .cancelled, nil:
            Issue.record("選択した画像が返らなかった")
        }
    }
}

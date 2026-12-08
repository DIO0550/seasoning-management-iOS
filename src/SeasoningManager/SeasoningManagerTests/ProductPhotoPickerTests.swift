import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import SeasoningManager

extension ProductPhotoState {
    func selectAndWait(_ item: PhotosPickerItem = PhotosPickerItem(itemIdentifier: "photo")) async throws {
        selection = item
        let task = try #require(loadingTask)
        await task.value
    }
}

@MainActor
struct ProductPhotoPickerTests {
    /// 取消を無視するプロバイダーを再現し、到着順はテストから決める。
    @MainActor
    private final class PendingRead {
        private var reply: CheckedContinuation<Result<Data, ProductPhotoError>, Never>?
        private var started: CheckedContinuation<Void, Never>?

        func read() async -> Result<Data, ProductPhotoError> {
            await withCheckedContinuation { continuation in
                reply = continuation
                started?.resume()
            }
        }

        func waitUntilStarted() async {
            guard reply == nil else {
                return
            }
            await withCheckedContinuation { started = $0 }
        }

        func finish(_ result: Result<Data, ProductPhotoError>) throws {
            let continuation = try #require(reply)
            continuation.resume(returning: result)
        }
    }

    static func imageData() throws -> Data {
        let encoded = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="
        return try #require(Data(base64Encoded: encoded))
    }

    private func read(_ data: Data) async throws -> Result<Data, ProductPhotoError> {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return await ProductPhotoLoader().read(url)
    }

    private func monochromePNG(width: Int, height: Int) throws -> Data {
        let rowBytes = (width + 7) / 8
        let pixels = Data(repeating: 0, count: rowBytes * height)
        let provider = try #require(CGDataProvider(data: pixels as CFData))
        let image = try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: rowBytes,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        )
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func fileAtByteLimitRetainsOriginalEncoding() async throws {
        // 1×1 TIFF。最後のストリップ以降の余白で、元の画素を変えずに容量境界を作る。
        let encoded =
            "SUkqAAgAAAAIAAABBAABAAAAAQAAAAEBBAABAAAAAQAAAAMBAwABAAAAAQAAAAYBAwABAAAAAQAAABEBBAABAAAAbgAAABYBBAABAAAAAQAAABcBBAABAAAAAQAAABwBAwABAAAAAQAAAAAAAAAA"
        var bytes = try #require(Data(base64Encoded: encoded))
        bytes.append(Data(repeating: 0, count: 5 * 1024 * 1024 - bytes.count))

        let result = try await read(bytes)
        #expect(try result.get() == bytes)
        bytes.append(0)
        guard case .failure(.fileTooLarge) = try await read(bytes) else {
            Issue.record("1バイト超過の写真を容量エラーとして拒否しなかった")
            return
        }
    }

    @Test func fileAtPixelLimitIsAcceptedAndLargerImageIsRejected() async throws {
        let atLimit = try monochromePNG(width: 5_000, height: 4_000)
        let result = try await read(atLimit)
        #expect(try result.get() == atLimit)

        let aboveLimit = try monochromePNG(width: 5_000, height: 4_001)
        guard case .failure(.tooManyPixels) = try await read(aboveLimit) else {
            Issue.record("2,000万画素を超えた写真を画素数エラーとして拒否しなかった")
            return
        }
    }

    enum DamagedFile: CaseIterable {
        case empty
        case garbage
        case truncatedPixelData
        case missingEnd
        case endInsideAnotherChunk

        func bytes(from png: Data) -> Data {
            switch self {
            case .empty:
                return Data()
            case .garbage:
                return Data([1, 2, 3])
            case .truncatedPixelData:
                // ヘッダーと寸法は残し、圧縮された画素データの手前で切る。
                return Data(png.prefix(41))
            case .missingEnd:
                return Data(png.dropLast(12))
            case .endInsideAnotherChunk:
                // 独自の補助チャンク prIV に正しい IEND の12バイトを埋め込む。ファイルの終端チャンクは欠落。
                var data = Data(png.dropLast(12))
                data.append(contentsOf: [0, 0, 0, 12])
                data.append(contentsOf: "prIV".utf8)
                data.append(png.suffix(12))
                data.append(contentsOf: [0xdb, 0xa6, 0xdb, 0xd2])
                return data
            }
        }
    }

    @Test(arguments: DamagedFile.allCases)
    func damagedAndEmptyFilesAreRejected(_ damage: DamagedFile) async throws {
        let bytes = damage.bytes(from: try Self.imageData())
        let result = try await read(bytes)
        guard case .failure(.invalidImage) = result else {
            Issue.record("画像エラーを期待した。入力: \(damage)、結果: \(result)")
            return
        }
    }

    @Test func cancelledReadStopsBeforeOpeningFile() async {
        let missingFile = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let read = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await ProductPhotoLoader().read(missingFile)
        }

        guard case .failure(.cancelled) = await read.value else {
            Issue.record("取消済みの読み込みがファイルにアクセスした")
            return
        }
    }

    @Test func missingFileRetainsUnderlyingError() async {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        guard case .failure(.loading(let error)) = await ProductPhotoLoader().read(url) else {
            Issue.record("存在しないファイルのエラーを保持しなかった")
            return
        }
        #expect((error as NSError).domain == NSCocoaErrorDomain)
    }

    @Test func newPhotoIsUnsetAndUnchangedPhotoUsesLatestOriginal() {
        let state = ProductPhotoState()
        #expect(state.image(original: nil) == nil)
        #expect(state.image(original: Data([1])) == Data([1]))
        #expect(state.image(original: Data([2])) == Data([2]))
        #expect(!state.isLoading)
        #expect(state.error == nil)
    }

    @Test func samePhotoCanBeSelectedAgainAfterFailure() async throws {
        let item = PhotosPickerItem(itemIdentifier: "same")
        let data = try Self.imageData()
        var selections = [PhotosPickerItem]()
        let state = ProductPhotoState { selected in
            selections.append(selected)
            return selections.count == 1 ? .failure(.unavailable) : .success(data)
        }

        try await state.selectAndWait(item)
        #expect(state.error?.message != nil)
        #expect(state.image(original: Data([2])) == Data([2]))
        #expect(state.selection == nil)

        state.selection = item
        #expect(state.isLoading)
        #expect(state.error == nil)
        let retry = try #require(state.loadingTask)
        await retry.value

        #expect(selections == [item, item])
        #expect(state.image(original: nil) == data)
        #expect(!state.isLoading)
        #expect(await ProductPhotoLoader().preview(for: data) != nil)
    }

    @Test func failedReplacementKeepsPreviouslySelectedImage() async throws {
        let data = try Self.imageData()
        let first = PhotosPickerItem(itemIdentifier: "first")
        let state = ProductPhotoState { item in item == first ? .success(data) : .failure(.invalidImage) }

        try await state.selectAndWait(first)
        try await state.selectAndWait(PhotosPickerItem(itemIdentifier: "broken"))

        #expect(state.image(original: nil) == data)
        #expect(state.error?.message != nil)
        state.remove()
        #expect(state.error == nil)
    }

    @Test(arguments: [false, true], [false, true])
    func olderCompletionCannotOverwriteNewerSelection(_ oldFails: Bool, _ olderFinishesFirst: Bool) async throws {
        let old = PendingRead()
        let current = PendingRead()
        let first = PhotosPickerItem(itemIdentifier: "first")
        let state = ProductPhotoState { item in
            if item == first {
                return await old.read()
            }
            return await current.read()
        }
        state.selection = first
        let previousTask = try #require(state.loadingTask)
        await old.waitUntilStarted()
        state.selection = PhotosPickerItem(itemIdentifier: "second")
        let currentTask = try #require(state.loadingTask)
        await current.waitUntilStarted()
        #expect(previousTask.isCancelled)

        let stale: Result<Data, ProductPhotoError> = oldFails ? .failure(.unavailable) : .success(Data([1]))
        if olderFinishesFirst {
            try old.finish(stale)
            await previousTask.value
            #expect(state.isLoading)
            #expect(state.image(original: nil) == nil)
            #expect(state.error == nil)
        }
        try current.finish(.success(Data([2])))
        await currentTask.value
        if !olderFinishesFirst {
            try old.finish(stale)
            await previousTask.value
        }

        #expect(state.image(original: nil) == Data([2]))
        #expect(!state.isLoading)
        #expect(state.error == nil)
    }

    @Test(arguments: [false, true])
    func cancellationOrRemovalDuringReplacementIgnoresLateResult(_ remove: Bool) async throws {
        let first = PhotosPickerItem(itemIdentifier: "first")
        let pending = PendingRead()
        let state = ProductPhotoState { item in
            if item == first {
                return .success(Data([1]))
            }
            return await pending.read()
        }
        try await state.selectAndWait(first)
        state.selection = PhotosPickerItem(itemIdentifier: "replacement")
        let task = try #require(state.loadingTask)
        await pending.waitUntilStarted()

        if remove {
            state.remove()
        } else {
            state.cancelLoading()
        }
        #expect(task.isCancelled)
        #expect(!state.isLoading)
        try pending.finish(.success(Data([2])))
        await task.value

        #expect(state.image(original: Data([3])) == (remove ? nil : Data([1])))
        #expect(state.error == nil)
    }

    @Test func cancelledReadPreservesOriginalWithoutError() async throws {
        let state = ProductPhotoState { _ in .failure(.cancelled) }
        try await state.selectAndWait()
        #expect(state.image(original: Data([1])) == Data([1]))
        #expect(!state.isLoading)
        #expect(state.error == nil)
    }
}

import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated enum ProductPhotoError: Error, Sendable {
    case unavailable
    case invalidImage
    case fileTooLarge
    case tooManyPixels
    case loading(any Error)
    case cancelled

    var message: String? {
        switch self {
        case .unavailable:
            return "写真のデータを取得できませんでした。もう一度写真を選んでください。"
        case .invalidImage:
            return "画像として読み込めませんでした。別の写真を選んでください。"
        case .fileTooLarge:
            return "写真の容量が大きすぎます。5 MiB以下の写真を選んでください。"
        case .tooManyPixels:
            return "写真の画素数が多すぎます。2,000万画素以下の写真を選んでください。"
        case .loading(let underlying):
            return "写真を読み込めませんでした。\(underlying.localizedDescription) もう一度写真を選んでください。"
        case .cancelled:
            return nil
        }
    }
}

/// 提供された一時URLが有効な間に検査を終え、商品写真の失敗理由もそのまま受け渡す。
nonisolated private struct ImportedProductPhoto: Transferable {
    private static let reader = ProductPhotoLoader()
    let result: Result<Data, ProductPhotoError>

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            Self(result: await reader.read(file.file))
        }
    }
}

actor ProductPhotoLoader {
    private let maxBytes = 5 * 1024 * 1024
    private let maxPixels = 20_000_000
    private let metadataOptions = [kCGImageSourceShouldCache: false] as CFDictionary

    static func load(_ item: PhotosPickerItem) async -> Result<Data, ProductPhotoError> {
        do {
            try Task.checkCancellation()
            let photo = try await item.loadTransferable(type: ImportedProductPhoto.self)
            try Task.checkCancellation()
            return photo?.result ?? .failure(.unavailable)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            return .failure(.loading(error))
        }
    }

    func read(_ file: URL) -> Result<Data, ProductPhotoError> {
        do {
            try Task.checkCancellation()
            let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, let size = info.fileSize, size > 0 else {
                return .failure(.invalidImage)
            }

            guard size <= maxBytes else {
                return .failure(.fileTooLarge)
            }

            let fileSource = CGImageSourceCreateWithURL(file as CFURL, metadataOptions)
            if let error = dimensionsError(in: fileSource) {
                return .failure(error)
            }

            try Task.checkCancellation()
            let handle = try FileHandle(forReadingFrom: file)
            // 読み取り専用ファイルを閉じる。closeの結果は取得済みの画像データに影響しない。
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: maxBytes + 1) else {
                return .failure(.invalidImage)
            }

            guard data.count <= maxBytes else {
                return .failure(.fileTooLarge)
            }

            guard data.count == size else {
                return .failure(.invalidImage)
            }

            try Task.checkCancellation()
            // ファイルの事前検査後に内容が変わっていても、実際に保存するバイト列の寸法で判定する。
            guard let source = CGImageSourceCreateWithData(data as CFData, metadataOptions) else {
                return .failure(.invalidImage)
            }

            if let error = dimensionsError(in: source) {
                return .failure(error)
            }

            if CGImageSourceGetType(source) as String? == UTType.png.identifier, try !hasCompletePNGChunks(data) {
                return .failure(.invalidImage)
            }

            try Task.checkCancellation()
            let index = CGImageSourceGetPrimaryImageIndex(source)
            let decodeOptions = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            guard CGImageSourceCreateImageAtIndex(source, index, decodeOptions) != nil,
                CGImageSourceGetStatusAtIndex(source, index) == .statusComplete
            else {
                return .failure(.invalidImage)
            }

            return .success(data)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            return .failure(.loading(error))
        }
    }

    /// ImageIO は途切れた PNG の一部も復号できる。IDAT の後にチャンク境界で IEND が来たことを確かめる。
    private func hasCompletePNGChunks(_ data: Data) throws -> Bool {
        let signatureLength = 8
        let chunkOverhead = 12  // 長さ・種別・CRC が各4バイト
        var offset = data.startIndex + signatureLength
        var hasImageData = false
        while data.endIndex - offset >= chunkOverhead {
            try Task.checkCancellation()
            let length = data[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
            guard length <= data.endIndex - offset - chunkOverhead else {
                return false
            }

            let type = data[(offset + 4)..<(offset + 8)]
            if type.elementsEqual("IEND".utf8) {
                let crc = data[(offset + 8)..<(offset + 12)]
                return length == 0 && hasImageData && crc.elementsEqual([0xae, 0x42, 0x60, 0x82])
            }
            if type.elementsEqual("IDAT".utf8), length > 0 {
                hasImageData = true
            }
            offset += chunkOverhead + length
        }
        return false
    }

    private func dimensionsError(in source: CGImageSource?) -> ProductPhotoError? {
        guard let source, CGImageSourceGetCount(source) > 0 else {
            return .invalidImage
        }

        for index in 0..<CGImageSourceGetCount(source) {
            if Task.isCancelled {
                return .cancelled
            }

            guard
                let properties = CGImageSourceCopyPropertiesAtIndex(source, index, metadataOptions) as? [CFString: Any],
                let width = properties[kCGImagePropertyPixelWidth] as? Int,
                let height = properties[kCGImagePropertyPixelHeight] as? Int,
                width > 0, height > 0
            else {
                return .invalidImage
            }

            guard width <= maxPixels / height else {
                return .tooManyPixels
            }
        }

        return nil
    }

    func preview(for data: Data) -> UIImage? {
        UIImage(data: data)
    }
}

import CoreFoundation
import CoreTransferable
import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
enum ScanPhotoImport {
    static func load(_ photo: PhotosPickerItem) async -> Result<UIImage, ScanPhotoImportFailure> {
        do {
            try Task.checkCancellation()
            let importedPhoto = try await photo.loadTransferable(type: ScanPhotoFile.self)
            try Task.checkCancellation()

            guard let importedPhoto, let image = UIImage(data: importedPhoto.data) else {
                return .failure(.invalidImage)
            }
            return .success(image)
        } catch let error as ScanPhotoImportFailure {
            return .failure(error)
        } catch {
            guard !Task.isCancelled else {
                return .failure(.cancelled)
            }
            return .failure(.loading(error))
        }
    }
}

private nonisolated struct ScanPhotoFile: Transferable, Sendable {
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
            throw ScanPhotoImportFailure.invalidImage
        }
        guard fileSize <= Self.maximumFileSize else {
            throw ScanPhotoImportFailure.tooLarge
        }

        try Self.validateDimensions(of: fileURL)
        let file = try FileHandle(forReadingFrom: fileURL)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: fileSize + 1), data.count == fileSize else {
            throw ScanPhotoImportFailure.invalidImage
        }

        self.data = data
    }

    private static func validateDimensions(of fileURL: URL) throws {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options) else {
            throw ScanPhotoImportFailure.invalidImage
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
            throw ScanPhotoImportFailure.invalidImage
        }
        guard width <= maximumPixelCount / height else {
            throw ScanPhotoImportFailure.tooLarge
        }
    }
}

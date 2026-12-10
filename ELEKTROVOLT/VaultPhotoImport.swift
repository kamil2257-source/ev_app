import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct VaultPhotoSelection {
    let file: URL
    let name: String
    let asset: PHAsset?
    let modified: Date?
    let canRemove: Bool
}

enum VaultPhotoImport {
    static func original(_ result: PHPickerResult, move: Bool, session: VaultFileSession) async throws -> VaultPhotoSelection {
        var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if move && access == .notDetermined {
            access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        try session.check()
        if let id = result.assetIdentifier, [.limited, .authorized].contains(access),
           let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject {
            let resources = PHAssetResource.assetResources(for: asset)
            if resources.count == 1, let resource = resources.first, [.photo, .video].contains(resource.type) {
                let file = try session.temporaryFile(ext: (resource.originalFilename as NSString).pathExtension)
                let options = PHAssetResourceRequestOptions(); options.isNetworkAccessAllowed = true
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    PHAssetResourceManager.default().writeData(for: resource, toFile: file, options: options) { error in
                        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                    }
                }
                try session.check()
                return VaultPhotoSelection(file: file, name: resource.originalFilename, asset: asset,
                                           modified: asset.modificationDate, canRemove: asset.canPerform(.delete))
            }
        }

        // A Live Photo/RAW pair, a nondestructively edited asset, or a file
        // without full read permission can have more than one original resource.
        // Save the selected representation and leave that source intact.
        let provider = result.itemProvider
        guard let type = provider.registeredTypeIdentifiers.first(where: { value in
            guard let type = UTType(value) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie)
        }) else { throw VaultItemIssue.unavailable }
        let ext = UTType(type)?.preferredFilenameExtension ?? "data"
        let file = try session.temporaryFile(ext: ext)
        let name = "Import." + ext
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                do {
                    if let error { throw error }
                    try session.check()
                    guard let url else { throw VaultItemIssue.unavailable }
                    try FileManager.default.copyItem(at: url, to: file)
                    try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
                    try session.check()
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        return VaultPhotoSelection(file: file, name: name, asset: nil, modified: nil, canRemove: false)
    }

    static func remove(_ source: VaultPhotoSelection, session: VaultFileSession) async throws {
        try session.check()
        guard source.canRemove, let original = source.asset,
              let current = PHAsset.fetchAssets(withLocalIdentifiers: [original.localIdentifier], options: nil).firstObject,
              current.modificationDate == source.modified, PHAssetResource.assetResources(for: current).count == 1
        else { throw VaultItemIssue.changed }
        // Photos asks for system consent. Only this verified asset is targeted.
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets([current] as NSArray)
        }
    }
}

struct VaultPhotoPicker: UIViewControllerRepresentable {
    let selected: (PHPickerResult?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(selected: selected) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .any(of: [.images, .videos]); config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let selected: (PHPickerResult?) -> Void
        init(selected: @escaping (PHPickerResult?) -> Void) { self.selected = selected }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) { selected(results.first) }
    }
}

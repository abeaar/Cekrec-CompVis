import SwiftUI
import Photos

enum GalleryState {
    case idle, loading, loaded, denied
}

@Observable
class GalleryViewModel {
    var assets: [PHAsset] = []
    var loadedCount: Int = 0 // pagination
    var state: GalleryState = .idle
    var permissionMessage: String?
    var fullImages: [String: UIImage] = [:] //dictionaries cache to avoide reloading
    var currentIndex: Int = 0
    var actionError: String?

    private let pageSize: Int = 15
    private let prefetchThreshold: Int = 2

    func load() async {
        state = .loading
        permissionMessage = nil
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch current {
        case .authorized, .limited:
            fetchAssets()
        case .notDetermined:
            let result = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            switch result {
            case .authorized, .limited:
                fetchAssets()
            case .denied, .restricted:
                state = .denied
                permissionMessage = "Photo access was denied. Enable it in Settings to view your gallery."
            case .notDetermined:
                state = .denied
                permissionMessage = "Photo access was not granted."
            @unknown default:
                state = .denied
                permissionMessage = "Photo access is unavailable."
            }
        case .denied:
            state = .denied
            permissionMessage = "Photo access is denied. Enable it in Settings to view your gallery."
        case .restricted:
            state = .denied
            permissionMessage = "Photo access is restricted on this device."
        @unknown default:
            state = .denied
            permissionMessage = "Photo access is unavailable."
        }
    }

    func fetchAssets() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        //configuration for iamge in photo settings
        let result = PHAsset.fetchAssets(with: .image, options: options)
        //save data from library that have .image type.
        //result is collection with PHFetchResult type
        var fetched: [PHAsset] = []
        //temporary array
        result.enumerateObjects { asset, _, _ in fetched.append(asset) }
        assets = fetched
        //fetch into global var
        loadedCount = min(pageSize, fetched.count)
        state = .loaded
    }

    //pagination algorithm
    func prefetchNextPageIfNeeded(currentIndex: Int) {
        guard state == .loaded else { return }
        //ensure the app isnt collecting any photo from library
        guard loadedCount < assets.count else { return }
        //if there are actually any more photos left to load. in this case 50 pcs
        if currentIndex >= loadedCount - prefetchThreshold {
            loadedCount = min(loadedCount + pageSize, assets.count)
        }
    }

    /// Prefetch the photos immediately before and after the current index so
    /// swiping doesn't show a black flash.
    func prefetchNeighbors(of index: Int) {
        guard state == .loaded else { return }
        let neighbors = [index - 1, index + 1]
        for neighbor in neighbors where assets.indices.contains(neighbor) {
            Task { await loadImage(at: neighbor) }
        }
    }

    func loadImage(at index: Int) async {
        guard assets.indices.contains(index) else { return }
        let asset = assets[index]
        let id = asset.localIdentifier
        if fullImages[id] != nil { return }
        let image = await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.isSynchronous = false
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                guard let data, let image = UIImage(data: data) else {
                    continuation.resume(returning: nil); return
                }
                continuation.resume(returning: image)
            }
        }
        fullImages[id] = image
    }
    
    
    var currentAsset: PHAsset? {
        guard assets.indices.contains(currentIndex) else { return nil }
        return assets[currentIndex]
    }
    
    var currentImage: UIImage? { image(at: currentIndex) }

    func image(at index: Int) -> UIImage? {
        guard assets.indices.contains(index) else { return nil }
        return fullImages[assets[index].localIdentifier]
    }

    func toggleFavorite() async {
        guard let asset = currentAsset else { return }
        do {
            try await Self.setFavorite(!asset.isFavorite, for: asset)
            let id = asset.localIdentifier
            if let updated = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
               let index = assets.firstIndex(where: { $0.localIdentifier == id }) {
                assets[index] = updated
            }
        } catch {
            actionError = "The favorite could not be changed."
        }
    }

    /// iOS asks the user to confirm before the photo is deleted.
    func deleteCurrent() async {
        guard let asset = currentAsset else { return }
        do {
            try await Self.delete(asset)
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return
        } catch {
            actionError = "The photo could not be deleted."
            return
        }
        let id = asset.localIdentifier
        guard let index = assets.firstIndex(where: { $0.localIdentifier == id }) else { return }
        loadedCount = min(loadedCount, assets.count - 1)
        assets.remove(at: index)
        fullImages[id] = nil
        currentIndex = max(0, min(currentIndex, assets.count - 1))
        prefetchNextPageIfNeeded(currentIndex: currentIndex)
        prefetchNeighbors(of: currentIndex)
        await loadImage(at: currentIndex)
    }

    // Photos runs these blocks on its own queue, so they stay off the main actor.
    nonisolated private static func setFavorite(_ value: Bool, for asset: PHAsset) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).isFavorite = value
        }
    }

    nonisolated private static func delete(_ asset: PHAsset) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets([asset] as NSArray)
        }
    }

    var isDenied: Bool { state == .denied }
    var isLimited: Bool {
        PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
    }
    var headerTitle: String {
        guard let date = currentAsset?.creationDate else { return "Photo" }
        return date.formatted(.dateTime.weekday(.wide).day().month())
    }

    var headerSubtitle: String {
        guard let date = currentAsset?.creationDate else { return "" }
        return date.formatted(.dateTime.hour().minute())
    }
}

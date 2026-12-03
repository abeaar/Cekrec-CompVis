import SwiftUI
import Photos

struct PhotoInfoView: View {
    let asset: PHAsset
    @Environment(\.dismiss) private var dismiss

    private var fileName: String {
        PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "Unknown"
    }

    var body: some View {
        NavigationStack {
            List {
                if let date = asset.creationDate {
                    LabeledContent("Date", value: date.formatted(date: .long, time: .shortened))
                }
                LabeledContent("File", value: fileName)
                LabeledContent("Size", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
                LabeledContent("Favorite", value: asset.isFavorite ? "Yes" : "No")
            }
            .navigationTitle("Photo Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

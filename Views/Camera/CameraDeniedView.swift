import SwiftUI
import UIKit

/// Shown instead of the camera when Cekrec is not allowed to use it.
struct CameraDeniedView: View {
    /// True when parental controls or a device policy block the camera, so the user cannot turn it on here.
    let isRestricted: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            Text("Camera Access Is Off")
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.callout)
                .foregroundStyle(.white.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if !isRestricted {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    label("Open Settings")
                }
            }
            NavigationLink {
                GalleryView()
            } label: {
                label("Open Gallery")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var message: String {
        isRestricted
            ? "The camera is restricted on this iPhone, so Cekrec cannot take photos."
            : "Cekrec needs the camera to take photos. Turn on Camera for Cekrec in Settings."
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .glassEffect(.regular.interactive(), in: Capsule())
    }
}

#Preview {
    NavigationStack {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraDeniedView(isRestricted: false)
        }
    }
}

import AVFoundation
import SwiftUI

struct ContentView: View {
    @State private var cameraManager = CameraManager()
    @State private var visionManager = VisionManager()
    @State private var selectedGrid: GridType = .none
    @State private var showGallery: Bool = false
    @State private var path: NavigationPath = .init()
    
    @GestureState private var pinchZoomFactor: CGFloat = 1.0
    @State private var currentZoomFactor: CGFloat = 1.0
    
    private var flashIcon: String {
        switch cameraManager.flashMode {
        case .off:
            return "bolt.slash.fill"
        case .on:
            return "bolt.fill"
        case .auto:
            return "bolt.badge.automatic.fill"
        @unknown default:return "bolt.slash.fill"
        }
    }
    
    private var isCameraBlocked: Bool {
        cameraManager.authorizationStatus == .denied || cameraManager.authorizationStatus == .restricted
    }

    var body: some View {
        // Zstack I untuk layering semua UI (camera UI, viewfinder,vision etc)
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if cameraManager.authorizationStatus == .authorized {
                    GeometryReader { geo in
                        let screenWidth = geo.size.width
                        let previewHeight = screenWidth * (16.0 / 9.0)
                        ZStack {
                            // karena pake UIViewRepresentable secara otomatis nge call func makeUIView, makeCoordinator.
                            CameraPreview(session: cameraManager.session, cameraManager: cameraManager)
                                .gesture(
                                    MagnifyGesture()
                                        .updating($pinchZoomFactor) { value, state, _ in
                                            // ini bakal run terus selama jari nge pinch
                                            state = value.magnification
                                            let newZoom = currentZoomFactor * state
                                            cameraManager.zoom(factor: newZoom)
                                        }
                                        .onEnded { _ in
                                            currentZoomFactor = cameraManager.zoomFactor
                                        }
                                )
                            if !visionManager.detectedSubjects.isEmpty {
                                BoundingBoxView(subjects: visionManager.detectedSubjects)
                            }
                            if selectedGrid != .none {
                                GridOverlayView(
                                    gridType: selectedGrid,
                                    subjects: visionManager.detectedSubjects
                                )
                            }
                            if cameraManager.showCaptureFlash {
                                Color.white
                                    .transition(.opacity)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                    .ignoresSafeArea()
                }
                
                if isCameraBlocked {
                    CameraDeniedView(isRestricted: cameraManager.authorizationStatus == .restricted)
                } else {
                // Camera controls overlay
                VStack {
                    // top bar untuk flash dan ratio
                    HStack {
                        Button {
                            cameraManager.toggleFlash()
                        } label: {
                            Image(systemName: flashIcon)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                              
                        }
                        .glassEffect(.regular.interactive(), in: .circle)
                        
                        Spacer()
                        
                        Button {
                            cameraManager.aspect = cameraManager.aspect.next
                        } label: {
                            Text(cameraManager.aspect.rawValue)
                                .font(.caption)
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .glassEffect(.regular.interactive(), in: .circle)
                        }
                    }
                    .padding(.horizontal, 16)
                    
                    Spacer()
                    
                    VStack(alignment: .center) {
                        ZoomControlView(cameraManager: cameraManager)
                        HStack(alignment: .center) {
                            // Gallery button
                            NavigationLink {
//                                showGallery = true
                                GalleryView()
                                    
                            } label: {
                                Image(systemName: "photo.stack")
                                    .font(.title2)
                                    .foregroundStyle(.white)
                                    .frame(width: 45, height: 45)
                                    .glassEffect(.regular.interactive(), in: .circle)
                            }
                            .frame(width: 70)
                            
                            Spacer()
                            
                            // Shutter button
                            Button {
                                cameraManager.capturePhoto()
                            } label: {
                                
                                ZStack {
                                    Circle()
                                        .fill(.white.opacity(0.15))
                                        .frame(width: 78, height: 78)
                                        .glassEffect(in: .circle)
                                    Circle()
                                        .fill(.white)
                                        .frame(width: 62, height: 62)
                                }
                            }
                            .sensoryFeedback(.impact(weight: .medium), trigger: cameraManager.capturedPhotos.count)
                            
                            Spacer()
                            // Composition Button
                            Button {
                                selectedGrid = selectedGrid.next
                            } label: {
                                Image(systemName: selectedGrid.iconName)
                                    .font(.title2)
                                    .foregroundStyle(.white)
                                    .frame(width: 45, height: 45)
                                    .glassEffect(.regular.interactive(), in: .circle)
                            }
                            .frame(width: 70)
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 30)
                    }
                }.frame(maxWidth: .infinity)
                }
            }
//            .fullScreenCover(isPresented: $showGallery) {
//                GalleryView()
//            }
            .onAppear {
                cameraManager.visionManager = visionManager
                cameraManager.checkAuthorization()
            }
            .onChange(of: cameraManager.zoomFactor) { _, newZoom in
                // a tap on a zoom button changes where the next pinch starts
                if pinchZoomFactor == 1.0 { currentZoomFactor = newZoom }
            }
            .animation(.easeInOut(duration: 0.12), value: cameraManager.showCaptureFlash)
        }
        
    }
}

#Preview {
    ContentView()
}

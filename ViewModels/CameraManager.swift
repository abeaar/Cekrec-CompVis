import AVFoundation
import SwiftUI
import Observation

@Observable
class CameraManager : NSObject, AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate{
    var captureImage : IdentifiableImage?
    var isSessionRunning = false
    var authorizationStatus: AVAuthorizationStatus = .notDetermined
    var flashMode: AVCaptureDevice.FlashMode = .off
    var zoomFactor: CGFloat = 1.0
    
    var capturedPhotos: [IdentifiableImage] = []
    var lastCapturedImage: UIImage?
    var showCaptureFlash: Bool = false
    var aspect: PhotoAspect = .wide
    /// The smallest zoom shown to the user: 0.5 with an ultra-wide camera, 1 without.
    private(set) var minZoomFactor: CGFloat = 1.0
    private let maxZoomFactor: CGFloat = 5.0
    /// Turns the camera's own zoom number into the one shown to the user (on a camera with ultra-wide, 2 is shown as 1×).
    private var zoomMultiplier: CGFloat = 1.0
    
    weak var visionManager: VisionManager?
    // main capture session handle
    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var currentInput: AVCaptureDeviceInput?
    private var isSessionConfigured = false

    
    private let sessionQueue = DispatchQueue(label: "com.customcamera.sessionQueue")
    private let videoOutputQueue = DispatchQueue(label: "com.customcamera.videoOutputQueue", qos: .userInitiated)
    
    override init() {
        super.init()
    }
    
    func checkAuthorization() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async {
                self.authorizationStatus = .authorized
            }
            self.setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.authorizationStatus = granted ? .authorized : .denied
                }
                if granted {
                    self?.setupSession()
                }
            }
        case .denied, .restricted:
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            DispatchQueue.main.async {
                self.authorizationStatus = status
            }
        @unknown default:
            DispatchQueue.main.async {
                self.authorizationStatus = .denied
            }
        }
    }

    private func setupSession() {
        // setup capture session 
        sessionQueue.async { [weak self] in
        // maksa setup code untuk berjalan di background thread berbeda (sessionQueue) biar gak ganggu UI
            guard let self = self else { return }
            // if session sudah berjalan maka tidak perlu setup lagi
            if self.isSessionConfigured {
                if !self.session.isRunning {
                    self.session.startRunning()
                    DispatchQueue.main.async {
                        self.isSessionRunning = self.session.isRunning
                    }
                }
                return
            }
            
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            
            // ambil device camera belakang sebagai input
            // pilih kamera yang punya ultra-wide kalau ada, supaya 0.5× bisa dipakai
            guard let camera = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),

            let input = try? AVCaptureDeviceInput(device: camera) else {
                print("failed to access camera")
                self.session.commitConfiguration()
                return
            }
            // input dioper ke if else dibawah
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.currentInput = input
            }
            
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
                self.photoOutput.maxPhotoQualityPrioritization = .quality
            }
            
            // ini buat video output ke Vision manager, Input video diambil dari output photo
            if self.session.canAddOutput(self.videoOutput) {
                self.videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                // maksa frame camera dari output diubah jadi color format 32BGRA untuk vision manager
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
                self.session.addOutput(self.videoOutput)
                
                if let connection = self.videoOutput.connection(with: .video) {
                    if #available(iOS 17.0, *) {
                        if connection.isVideoRotationAngleSupported(90) {
                            connection.videoRotationAngle = 90
                        }
                    } else {
                        if connection.isVideoOrientationSupported {
                            connection.videoOrientation = .portrait
                        }
                    }
                }
            }
            
            self.session.commitConfiguration()
            self.isSessionConfigured = true
            self.startAtOneTimesZoom(camera)
            self.session.startRunning()
            
            // update UI state 
            DispatchQueue.main.async {
                self.isSessionRunning = self.session.isRunning
            }
        }
    }
    
    
    /// A camera with ultra-wide starts at its widest view (0.5×), so move it to 1× first.
    private func startAtOneTimesZoom(_ camera: AVCaptureDevice) {
        let multiplier = camera.displayVideoZoomFactorMultiplier
        zoomMultiplier = multiplier
        let minimum = camera.minAvailableVideoZoomFactor * multiplier
        if (try? camera.lockForConfiguration()) != nil {
            camera.videoZoomFactor = max(camera.minAvailableVideoZoomFactor, 1 / multiplier)
            camera.unlockForConfiguration()
        }
        DispatchQueue.main.async {
            self.minZoomFactor = minimum
            self.zoomFactor = 1.0
        }
    }

    func capturePhoto() {
        // maksa setup code untuk berjalan di background thread berbeda (sessionQueue) biar gak ganggu UI
        sessionQueue.async {
            [weak self] in
            // if session sudah berjalan maka tidak perlu setup lagi
            guard let self = self else {return}
            // taking a photo without a working camera would crash the app
            guard self.photoOutput.connection(with: .video)?.isActive == true else { return }
            let settings = AVCapturePhotoSettings()
            settings.flashMode = self.flashMode
            if self.photoOutput.isHighResolutionCaptureEnabled {
                settings.isHighResolutionPhotoEnabled = true
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
    
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            print("photo capture error \(error.localizedDescription)")
            return
        }
        //extract image data
        guard let imageData = photo.fileDataRepresentation(),
              let fullImage = UIImage(data: imageData) else {
            print ("failed to convert photo to image")
            return
        }
        let uiImage = cropped(fullImage)
        // persist to the system Photos library so the gallery can read it back
        UIImageWriteToSavedPhotosAlbum(uiImage, nil, nil, nil)
        //update UI on main thread
        DispatchQueue.main.async{
            [weak self] in
            guard let self = self else { return }
            
            let identifiable = IdentifiableImage(image: uiImage)
            self.captureImage = identifiable
            self.lastCapturedImage = uiImage
            self.capturedPhotos.insert(identifiable, at: 0)
            
            // Trigger flash animation
            self.showCaptureFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.showCaptureFlash = false
            }
        }
    }
    /// Trims the photo to the chosen shape.
    private func cropped(_ image: UIImage) -> UIImage {
        guard let source = image.cgImage else { return image }
        let rect = aspect.cropRect(width: CGFloat(source.width), height: CGFloat(source.height))
        guard let result = source.cropping(to: rect) else { return image }
        return UIImage(cgImage: result, scale: image.scale, orientation: image.imageOrientation)
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        autoreleasepool {
            visionManager?.processFrame(sampleBuffer)
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didDrop sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {

    }

    func toggleFlash(){
        flashMode = switch flashMode {
        case .off:
                .on
        case .on:
                .auto
        case .auto:
                .off
        @unknown default:
                .off
        }
    }
    func zoom(factor: CGFloat) {
        sessionQueue.async {
            [weak self] in
            guard let self = self,
                  let device = self.currentInput?.device else { return }
            
            do {
                try device.lockForConfiguration()
                let clamped = max(
                    self.minZoomFactor,
                    min(factor, min(self.maxZoomFactor, device.maxAvailableVideoZoomFactor * self.zoomMultiplier))
                )
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.25)
                device.ramp(
                    toVideoZoomFactor: max(device.minAvailableVideoZoomFactor, clamped / self.zoomMultiplier),
                    withRate: 5.0
                )
                CATransaction.commit()
                
                DispatchQueue.main.async {
                    self.zoomFactor = clamped
                }
                
                device.unlockForConfiguration()
            } catch {
                print("Zoom error \(error.localizedDescription)")
            }
        }
    }
    func setZoom(_ factor: CGFloat) {
         zoom(factor: factor)
     }
}


import AVFoundation
import UIKit

class CameraManager: NSObject, ObservableObject {
    @Published var previewLayer: AVCaptureVideoPreviewLayer?
    @Published var isAuthorized = false
    @Published var isUsingFrontCamera = false

    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private let sessionQueue = DispatchQueue(label: "com.photocoach.camera")
    private var frameDelegate: FrameDelegate?
    private var currentInput: AVCaptureDeviceInput?

    override init() {
        super.init()
        checkAuthorization()
    }

    func checkAuthorization() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async {
                self.isAuthorized = true
                print("Camera authorized")
            }
            setupCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.isAuthorized = granted
                    print("Camera permission granted: \(granted)")
                    if granted {
                        self?.setupCamera()
                    }
                }
            }
        default:
            DispatchQueue.main.async {
                self.isAuthorized = false
                print("Camera not authorized")
            }
        }
    }

    private func setupCamera() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }

            let session = AVCaptureSession()
            session.beginConfiguration()
            session.sessionPreset = .photo

            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  session.canAddInput(input) else {
                print("Failed to setup camera input")
                return
            }

            session.addInput(input)
            self.currentInput = input

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true

            if session.canAddOutput(output) {
                session.addOutput(output)
            }

            // Set up permanent frame delegate before starting session
            let delegate = FrameDelegate()
            output.setSampleBufferDelegate(delegate, queue: self.sessionQueue)

            session.commitConfiguration()

            DispatchQueue.main.async {
                self.captureSession = session
                self.videoOutput = output
                self.isUsingFrontCamera = true
                self.frameDelegate = delegate

                self.previewLayer = AVCaptureVideoPreviewLayer(session: session)
                self.previewLayer?.videoGravity = .resizeAspectFill
                print("Camera setup complete with front camera")
            }

            // Start the session after configuration
            session.startRunning()
            print("Camera session started")
        }
    }

    func toggleCamera() {
        sessionQueue.async { [weak self] in
            guard let self = self,
                  let session = self.captureSession,
                  let currentInput = self.currentInput else {
                return
            }

            session.beginConfiguration()

            // Remove current input
            session.removeInput(currentInput)

            // Get the opposite camera
            let newPosition: AVCaptureDevice.Position = currentInput.device.position == .back ? .front : .back
            guard let newCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newCamera),
                  session.canAddInput(newInput) else {
                // Restore original input if failed
                session.addInput(currentInput)
                session.commitConfiguration()
                print("Failed to switch camera")
                return
            }

            session.addInput(newInput)
            self.currentInput = newInput

            session.commitConfiguration()

            DispatchQueue.main.async {
                self.isUsingFrontCamera = (newPosition == .front)
                print("Switched to \(newPosition == .front ? "front" : "back") camera")
            }
        }
    }

    func startSession() {
        sessionQueue.async { [weak self] in
            guard let session = self?.captureSession, !session.isRunning else {
                print("Session already running or not available")
                return
            }
            session.startRunning()
            print("Session started from startSession()")
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            self?.captureSession?.stopRunning()
        }
    }

    func captureFrame() async -> UIImage? {
        guard let delegate = frameDelegate else {
            print("Frame delegate not ready")
            return nil
        }

        print("Requesting frame from delegate...")
        return await delegate.captureNextFrame()
    }

    // Permanent frame delegate that continuously receives frames
    private class FrameDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
        private var continuation: CheckedContinuation<UIImage?, Never>?
        private let lock = NSLock()

        func captureNextFrame() async -> UIImage? {
            return await withCheckedContinuation { continuation in
                lock.lock()
                self.continuation = continuation
                lock.unlock()
                print("Waiting for next frame...")

                // Timeout after 3 seconds
                DispatchQueue.global().asyncAfter(deadline: .now() + 3.0) { [weak self] in
                    self?.timeout()
                }
            }
        }

        private func timeout() {
            lock.lock()
            defer { lock.unlock() }

            if let cont = continuation {
                print("Frame capture timeout")
                continuation = nil
                cont.resume(returning: nil)
            }
        }

        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
            lock.lock()
            defer { lock.unlock() }

            guard let cont = continuation else {
                // No one is waiting for a frame
                return
            }

            continuation = nil

            guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                print("Failed to get image buffer")
                cont.resume(returning: nil)
                return
            }

            let ciImage = CIImage(cvPixelBuffer: imageBuffer)
            let context = CIContext()

            guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
                print("Failed to create CGImage")
                cont.resume(returning: nil)
                return
            }

            // Determine correct orientation based on device and camera position
            let deviceOrientation = UIDevice.current.orientation
            let imageOrientation: UIImage.Orientation

            // Get camera position from connection
            let isFrontCamera = connection.inputPorts.first?.sourceDevicePosition == .front

            switch deviceOrientation {
            case .portrait:
                imageOrientation = isFrontCamera ? .leftMirrored : .right
            case .portraitUpsideDown:
                imageOrientation = isFrontCamera ? .rightMirrored : .left
            case .landscapeLeft:
                imageOrientation = isFrontCamera ? .downMirrored : .up
            case .landscapeRight:
                imageOrientation = isFrontCamera ? .upMirrored : .down
            default:
                // Default to portrait
                imageOrientation = isFrontCamera ? .leftMirrored : .right
            }

            let image = UIImage(cgImage: cgImage, scale: 1.0, orientation: imageOrientation)

            // Resize to 640px long side with quality 0.75
            let resized = resizeImage(image, maxSize: 640)
            print("Frame captured and resized with orientation: \(imageOrientation.rawValue)")
            cont.resume(returning: resized)
        }

        private func resizeImage(_ image: UIImage, maxSize: CGFloat) -> UIImage {
            let size = image.size
            let ratio = maxSize / max(size.width, size.height)

            if ratio >= 1 {
                return image
            }

            let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)

            let renderer = UIGraphicsImageRenderer(size: newSize)
            return renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        }
    }
}

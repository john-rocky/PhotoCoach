import SwiftUI
import AVFoundation

class AppState: ObservableObject {
    @Published var coordinator: CoachCoordinator?
    @ObservedObject var cameraManager = CameraManager()
    @ObservedObject var openAI: OpenAIService
    let ttsManager = TTSManager()

    // HARDCODED API KEY - FOR DEMO ONLY
    private let hardcodedAPIKey = ""

    init() {
        self.openAI = OpenAIService(apiKey: hardcodedAPIKey)

        // Delay setup to ensure camera is initialized
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.setupWithAPIKey()
        }
    }

    func setupWithAPIKey() {
        let coord = CoachCoordinator(cameraManager: cameraManager, openAIService: openAI, ttsManager: ttsManager)
        coord.isAutoMode = true  // Enable auto mode
        coordinator = coord
        coord.start()
    }
}

struct ContentView: View {
    @StateObject private var appState = AppState()

    var body: some View {
        Group {
            if let coordinator = appState.coordinator {
                ContentBodyView(coordinator: coordinator, cameraManager: appState.cameraManager, openAI: appState.openAI)
            } else {
                Color.black.ignoresSafeArea()
            }
        }
    }
}

struct ContentBodyView: View {
    @ObservedObject var coordinator: CoachCoordinator
    @ObservedObject var cameraManager: CameraManager
    @ObservedObject var openAI: OpenAIService

    var body: some View {
        ZStack {
            // Before/After comparison view
            if coordinator.showBeforeAfter, let before = coordinator.beforeImage, let after = coordinator.afterImage {
                GeometryReader { geometry in
                    VStack(spacing: 0) {
                        // Before image (top)
                        ZStack(alignment: .topLeading) {
                            Image(uiImage: before)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: geometry.size.width, height: geometry.size.height / 2)
                                .background(Color.black)

                            Text("Before")
                                .font(.headline)
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.black.opacity(0.7))
                                )
                                .padding(16)
                        }

                        // After image (bottom)
                        ZStack(alignment: .topLeading) {
                            Image(uiImage: after)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: geometry.size.width, height: geometry.size.height / 2)
                                .background(Color.black)

                            Text("After")
                                .font(.headline)
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.black.opacity(0.7))
                                )
                                .padding(16)
                        }
                    }
                }
                .ignoresSafeArea()
            }
            // Full screen analyzing image (during request and first 2 seconds of speaking)
            else if let fullScreenImage = coordinator.fullScreenAnalyzingImage {
                Image(uiImage: fullScreenImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .ignoresSafeArea()
            }
            // Camera preview or captured image
            else if let capturedImage = coordinator.capturedImage {
                Image(uiImage: capturedImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .ignoresSafeArea()
                    .onAppear {
                        print("Showing captured image")
                    }
            } else {
                CameraPreviewView(cameraManager: cameraManager)
                    .ignoresSafeArea()
                    .opacity(cameraManager.isAuthorized ? 1 : 0)
                    .onAppear {
                        print("Showing camera preview")
                    }
            }

            if !cameraManager.isAuthorized {
                VStack(spacing: 20) {
                    Text("Camera Access Required")
                        .font(.headline)
                    Text("Please enable camera access in Settings")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                }
                .padding()
            }

            // Top left button - Back to live mode
            if coordinator.capturedImage != nil {
                VStack {
                    HStack {
                        Button(action: {
                            coordinator.returnToLiveMode()
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 16, weight: .semibold))
                                Text("Live")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                        }
                        .padding(.leading, 20)
                        .padding(.top, 10)

                        Spacer()
                    }
                    Spacer()
                }
            }

            // Icon overlay at top right
            VStack {
                HStack {
                    Spacer()

                    if coordinator.showBeforeAfter {
                        // Show "good" icon during before/after
                        Image("good")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 80, height: 80)
                            .padding(.trailing, 20)
                            .padding(.top, 60)
                    } else if !coordinator.currentAdvice.isEmpty && coordinator.state == .speaking {
                        // Show "advice" icon during advice speaking
                        Image("advice")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 80, height: 80)
                            .padding(.trailing, 20)
                            .padding(.top, 60)
                    }
                }
                Spacer()
            }

            // Advice overlay at top
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    // Current advice with OK animation
                    if !coordinator.currentAdvice.isEmpty {
                        if coordinator.currentAdvice.hasPrefix("OK:") {
                            // Show OK with animation
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 60))
                                    .foregroundColor(.green)
                                    .scaleEffect(1.0)
                                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: coordinator.currentAdvice)

                                Text(coordinator.currentAdvice.replacingOccurrences(of: "OK: ", with: ""))
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                            }
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: 15)
                                    .fill(Color.black.opacity(0.8))
                            )
                            .padding(.horizontal)
                        } else {
                            ScrollingTextView(text: coordinator.currentAdvice)
                                .frame(height: 50)
                                .padding(.top, 5)
                        }
                    }

                    // Error message
                    if let error = coordinator.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(.horizontal)
                    }

                    // State indicator
                    HStack(spacing: 6) {
                        Circle()
                            .fill(stateColor(coordinator.state))
                            .frame(width: 8, height: 8)

                        Text(stateText(coordinator.state))
                            .font(.caption2)
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.5))
                    )
                }
                .padding(.top, 50)

                Spacer()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Only show buttons in live mode
            if !coordinator.showBeforeAfter && coordinator.fullScreenAnalyzingImage == nil && coordinator.capturedImage == nil {
                ZStack {
                    Button(action: {
                        coordinator.captureManually()
                    }) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 70, height: 70)
                            .overlay(
                                Circle()
                                    .stroke(Color.white, lineWidth: 3)
                                    .frame(width: 80, height: 80)
                            )
                    }

                    HStack {
                        Spacer()

                        VStack(spacing: 10) {
                            // Model toggle button
                            Button(action: {
                                openAI.toggleModel()
                            }) {
                                Text(openAI.currentModel == "gpt-4o" ? "4o" : "mini")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(width: 44, height: 44)
                                    .background(Circle().fill(Color.black.opacity(0.6)))
                            }

                            // Camera toggle button
                            Button(action: {
                                cameraManager.toggleCamera()
                            }) {
                                Image(systemName: "camera.rotate.fill")
                                    .font(.title2)
                                    .foregroundColor(.white)
                                    .padding()
                                    .background(Circle().fill(Color.black.opacity(0.6)))
                            }
                        }
                    }
                    .padding(.trailing, 20)
                }
                .padding(.bottom, 12)
            }
        }
    }

    private func stateColor(_ state: CoachState) -> Color {
        switch state {
        case .idle:
            return .gray
        case .capturing:
            return .blue
        case .requesting:
            return .yellow
        case .checking:
            return .orange
        case .speaking:
            return .green
        }
    }

    private func stateText(_ state: CoachState) -> String {
        switch state {
        case .idle:
            return "Try and press shutter"
        case .capturing:
            return "Capturing"
        case .requesting:
            return "Analyzing"
        case .checking:
            return "Checking"
        case .speaking:
            return "Speaking"
        }
    }
}

struct ScrollingTextView: View {
    let text: String
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Black outline
                Text(text)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(.black)
                    .offset(x: offset + 1, y: 1)
                Text(text)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(.black)
                    .offset(x: offset - 1, y: -1)
                Text(text)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(.black)
                    .offset(x: offset + 1, y: -1)
                Text(text)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(.black)
                    .offset(x: offset - 1, y: 1)

                // White text
                Text(text)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .offset(x: offset)
            }
            .fixedSize(horizontal: true, vertical: false)
            .onAppear {
                let textWidth = text.widthOfString(usingFont: UIFont.systemFont(ofSize: 17, weight: .semibold))
                let screenWidth = geometry.size.width

                // Start from right edge
                offset = screenWidth

                // Animate to left edge
                withAnimation(.linear(duration: Double(textWidth + screenWidth) / 50)) {
                    offset = -textWidth
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

extension String {
    func widthOfString(usingFont font: UIFont) -> CGFloat {
        let fontAttributes = [NSAttributedString.Key.font: font]
        let size = self.size(withAttributes: fontAttributes)
        return size.width
    }
}

struct CameraPreviewView: UIViewRepresentable {
    @ObservedObject var cameraManager: CameraManager

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        print("CameraPreviewView makeUIView called")
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        print("CameraPreviewView updateUIView called, previewLayer: \(cameraManager.previewLayer != nil), bounds: \(uiView.bounds)")

        uiView.previewLayer = cameraManager.previewLayer
    }

    class PreviewView: UIView {
        var previewLayer: AVCaptureVideoPreviewLayer? {
            didSet {
                if let oldLayer = oldValue {
                    oldLayer.removeFromSuperlayer()
                }

                if let newLayer = previewLayer {
                    print("Setting new preview layer")
                    newLayer.videoGravity = .resizeAspectFill
                    layer.addSublayer(newLayer)
                    updateLayerFrame()
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            updateLayerFrame()
        }

        private func updateLayerFrame() {
            guard let previewLayer = previewLayer, bounds.size.width > 0, bounds.size.height > 0 else {
                return
            }

            print("Updating preview layer frame to: \(bounds)")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.frame = bounds
            CATransaction.commit()
        }
    }
}

#Preview {
    ContentView()
}

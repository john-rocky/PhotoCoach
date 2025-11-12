import Foundation
import UIKit
import Combine

enum CoachState {
    case idle
    case capturing
    case requesting
    case checking
    case speaking
}

class CoachCoordinator: ObservableObject {
    @Published var state: CoachState = .idle
    @Published var currentAdvice: String = ""
    @Published var errorMessage: String?
    @Published var capturedImage: UIImage?
    @Published var analyzingImage: UIImage?
    @Published var isAutoMode = true
    @Published var showBeforeAfter = false
    @Published var beforeImage: UIImage?
    @Published var afterImage: UIImage?
    @Published var fullScreenAnalyzingImage: UIImage?

    private let cameraManager: CameraManager
    private let openAIService: OpenAIService
    private let ttsManager: TTSManager

    private var timer: Timer?
    private let timerInterval: TimeInterval = 5.0
    private var currentRequestCancelled = false
    private var nextAdvice: String?
    private var isFirstRequest = true
    private var previousCheckImage: UIImage?
    private var consecutiveNotOkCount = 0

    init(cameraManager: CameraManager, openAIService: OpenAIService, ttsManager: TTSManager) {
        self.cameraManager = cameraManager
        self.openAIService = openAIService
        self.ttsManager = ttsManager
    }

    func start() {
        guard state == .idle else { return }
        cameraManager.startSession()
        print("CoachCoordinator started")
        // No automatic capture - wait for manual shutter button
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        ttsManager.stop()
        cameraManager.stopSession()
        state = .idle
    }

    func captureManually() {
        print("Manual capture triggered")

        // Cancel any ongoing request
        if state != .idle {
            print("Cancelling current request")
            currentRequestCancelled = true
            ttsManager.stop()
        }

        timer?.invalidate()
        timer = nil

        // Clear previous advice and image
        currentAdvice = ""
        capturedImage = nil

        // Force state to idle so manual capture can proceed
        state = .idle

        Task { @MainActor in
            await self.captureAndProcess(isManual: false)
        }
    }

    func returnToLiveMode() {
        print("Returning to live camera mode")

        // Cancel any ongoing operations
        currentRequestCancelled = true
        ttsManager.stop()
        timer?.invalidate()
        timer = nil

        // Clear captured image to show live preview
        capturedImage = nil
        currentAdvice = ""
        errorMessage = nil

        // Return to idle state
        state = .idle

        // Resume auto mode if enabled
        if isAutoMode {
            print("Resuming auto mode")
            scheduleNextCapture()
        }
    }

    private func scheduleNextCapture() {
        // Auto capture disabled - user must press shutter button
        print("Auto capture disabled, waiting for manual shutter press")
    }

    @MainActor
    private func captureAndProcess(isManual: Bool = false) async {
        guard state == .idle else {
            print("captureAndProcess called but state is \(state)")
            return
        }

        // Reset cancellation flag for new request
        currentRequestCancelled = false

        // State: capturing
        print("Starting capture (\(isManual ? "manual" : "auto"))...")
        state = .capturing
        errorMessage = nil

        guard let image = await cameraManager.captureFrame() else {
            print("Failed to capture frame")
            errorMessage = "Failed to capture frame"
            state = .idle
            if !isManual {
                scheduleNextCapture()
            }
            return
        }

        print("Frame captured successfully, size: \(image.size)")

        // Store captured image for display (only in manual mode)
        if isManual {
            print("Setting captured image for display")
            capturedImage = image
            print("Captured image set, current value: \(capturedImage != nil)")
        } else {
            // Clear captured image in auto mode to show live preview
            capturedImage = nil
            print("Cleared captured image for auto mode")
        }

        // Check if cancelled
        if currentRequestCancelled {
            print("Request cancelled before sending to API")
            state = .idle
            if !isManual {
                scheduleNextCapture()
            }
            return
        }

        // Determine if this is a check request (not first request and not manual)
        let isCheckRequest = !isFirstRequest && !isManual

        // State: requesting or checking
        state = isCheckRequest ? .checking : .requesting

        // Store image being analyzed (for thumbnail in auto mode)
        if !isManual {
            analyzingImage = image
            // Show full screen during analysis
            fullScreenAnalyzingImage = image
        }

        // Store images for before/after comparison
        if !isCheckRequest && !isManual {
            // This is a normal advice request - store as "before" image
            previousCheckImage = image
            print("Stored before image for comparison")
        }

        print("Requesting advice from OpenAI...")

        do {
            let (advice, next, isCheckMode, forceOk) = try await openAIService.getAdvice(for: image, isCheckRequest: isCheckRequest, consecutiveNotOkCount: consecutiveNotOkCount)

            if isFirstRequest {
                isFirstRequest = false
            }

            print("Received advice: \(advice), nextAdvice: \(next ?? "none"), isCheckMode: \(isCheckMode)")

            // Check if cancelled after receiving response (before playing audio)
            if currentRequestCancelled {
                print("Request cancelled after receiving response, not playing audio")
                state = .idle
                if !isManual {
                    scheduleNextCapture()
                }
                return
            }

            guard !advice.isEmpty else {
                errorMessage = "Received empty advice"
                state = .idle
                if !isManual {
                    scheduleNextCapture()
                }
                return
            }

            // Clear analyzing image thumbnail (but keep full screen for now)
            if !isManual {
                analyzingImage = nil
            }

            // Store next advice if provided
            nextAdvice = next

            // Check if this is an OK response
            if advice.hasPrefix("OK:") {
                currentAdvice = advice
                // Show OK animation
                state = .speaking

                // Reset consecutive not-ok count on OK
                consecutiveNotOkCount = 0

                if !isManual {
                    // Clear full screen image
                    fullScreenAnalyzingImage = nil

                    // Show before/after comparison if we have both images
                    if let before = previousCheckImage {
                        beforeImage = before
                        afterImage = image
                        showBeforeAfter = true
                        print("Showing before/after comparison: before=\(before.size), after=\(image.size)")
                    }

                    // Speak OK message (without clearing before/after)
                    ttsManager.speak(advice.replacingOccurrences(of: "OK: ", with: "")) { [weak self] in
                        Task { @MainActor in
                            guard let self = self else { return }

                            // After OK message ends, speak next advice while keeping before/after displayed
                            self.currentAdvice = ""
                            self.state = .idle

                            if let nextAdv = self.nextAdvice {
                                self.nextAdvice = nil
                                // Speak next advice, then clear before/after
                                self.speakAdviceWithBeforeAfter(nextAdv)
                            } else {
                                // No next advice, clear before/after and schedule
                                self.showBeforeAfter = false
                                self.beforeImage = nil
                                self.afterImage = nil
                                self.scheduleNextCapture()
                            }
                        }
                    }
                }
                return
            } else if isCheckMode && !forceOk {
                // Not OK response - increment counter
                consecutiveNotOkCount += 1
                print("Not OK, consecutive count: \(consecutiveNotOkCount)")
            }

            // Speak the advice
            speakAdvice(advice, isManual: isManual)

        } catch {
            print("Error getting advice: \(error)")
            errorMessage = "Error: \(error.localizedDescription)"

            // Clear all images and return to live mode
            fullScreenAnalyzingImage = nil
            showBeforeAfter = false
            beforeImage = nil
            afterImage = nil
            analyzingImage = nil

            state = .idle

            if !isManual {
                scheduleNextCapture()
            }
        }
    }

    private func speakAdvice(_ advice: String, isManual: Bool) {
        currentAdvice = advice

        // State: speaking
        state = .speaking
        print("Speaking advice...")

        ttsManager.speak(advice) { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }

                // Check if cancelled during speech
                if self.currentRequestCancelled {
                    print("Request was cancelled during speech")
                    self.state = .idle
                    self.fullScreenAnalyzingImage = nil
                    return
                }

                print("Finished speaking, returning to idle")
                // Clear full screen image after speech ends
                self.fullScreenAnalyzingImage = nil

                // Return to idle and schedule next capture (only in auto mode)
                self.state = .idle
                if !isManual {
                    self.scheduleNextCapture()
                }
            }
        }
    }

    private func speakAdviceWithBeforeAfter(_ advice: String) {
        currentAdvice = advice

        // State: speaking
        state = .speaking
        print("Speaking advice with before/after displayed...")

        ttsManager.speak(advice) { [weak self] in
            Task { @MainActor in
                guard let self = self else { return }

                // Check if cancelled during speech
                if self.currentRequestCancelled {
                    print("Request was cancelled during speech")
                    self.state = .idle
                    self.showBeforeAfter = false
                    self.beforeImage = nil
                    self.afterImage = nil
                    return
                }

                print("Finished speaking, clearing before/after and returning to idle")
                // Clear before/after after speech ends
                self.showBeforeAfter = false
                self.beforeImage = nil
                self.afterImage = nil
                self.currentAdvice = ""

                // Return to idle and schedule next capture
                self.state = .idle
                self.scheduleNextCapture()
            }
        }
    }
}

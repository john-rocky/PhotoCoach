# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Photo Coach is an iOS app that provides real-time photography advice using OpenAI Vision API and text-to-speech. The app captures camera frames every 5 seconds, sends them to GPT-4o for analysis, and speaks actionable photography tips to the user.

## Building and Running

Build and run the app in Xcode:
```bash
open PhotoCoach.xcodeproj
# Then press Cmd+R to build and run
```

Or build from command line:
```bash
xcodebuild -project PhotoCoach.xcodeproj -scheme PhotoCoach -destination 'platform=iOS Simulator,name=iPhone 15' build
```

The app requires camera permissions and will request them on first launch.

## Core Architecture

### Component Structure

- **PhotoCoachApp.swift**: App entry point
- **ContentView.swift**: Main UI with camera preview, advice overlay, and state indicators
- **CoachCoordinator.swift**: Central state machine orchestrating capture → request → speech cycle
- **CameraManager.swift**: AVFoundation camera session, frame capture, and camera switching
- **OpenAIService.swift**: Vision API client with dual-prompt system and advice history tracking
- **TTSManager.swift**: AVSpeechSynthesizer wrapper with completion callbacks

### State Machine Flow

`idle → capturing → requesting/checking → speaking → idle`

Managed by `CoachCoordinator`:
- **idle**: 5-second timer active, waiting for next cycle
- **capturing**: Frame capture in progress via `CameraManager.captureFrame()`
- **requesting**: Sending frame to OpenAI Vision API for new advice
- **checking**: Verifying if previous advice was followed (check requests only)
- **speaking**: TTS playback via `TTSManager.speak()`, blocks next cycle until completion

State transitions are strictly sequential—next cycle begins only after TTS finishes.

### Dual-Mode Prompting System

`OpenAIService` alternates between photographer and subject advice using request count modulo:
- **Photographer prompts** (requestCount % 4 == 1 or 2): Camera technique, composition, framing, lighting
- **Subject prompts** (requestCount % 4 == 0 or 3): Pose, expression, body position
- **Check requests**: After first request, every subsequent request first verifies if previous advice was followed:
  - If followed: Returns "OK: message" and fetches next advice (spoken after 2-second animation)
  - If not followed: Repeats the previous advice
- Advice history (last 5 items) sent with each request to prevent repetition

### Manual vs Auto Mode

- **Auto mode** (`isAutoMode = true`): Continuous 5-second loop, shows live camera preview
- **Manual mode**: Triggered by shutter button tap, freezes captured frame, allows return to live view
- Manual capture cancels any in-progress auto request and disables timer until returning to live mode

### Camera Frame Capture

`CameraManager` uses async/await pattern with permanent `FrameDelegate`:
1. Delegate continuously receives frames via `AVCaptureVideoDataOutput`
2. `captureFrame()` awaits next available frame using `CheckedContinuation`
3. Frame is converted to UIImage with correct orientation (handles front/back camera and device rotation)
4. Resized to 640px long side before returning
5. 3-second timeout if no frame available

### UI State Management

`ContentView` displays:
- Live camera preview (when `capturedImage == nil`)
- Frozen captured image (when `capturedImage != nil`, manual mode only)
- Advice text overlay with special animation for "OK:" responses (green checkmark, 2-second display)
- State indicator showing current phase (Waiting/Capturing/Analyzing/Checking/Speaking)
- Thumbnail of analyzing image (bottom left, auto mode only) with state indicator
- Shutter button (live mode) and "Back to Live" button (frozen mode)
- Model toggle button (4o/mini) and camera flip button (bottom right)

## Critical Rules

- **No frame overlap**: Next API request only sent after TTS playback completes
- **Cancellation handling**: Manual capture cancels auto requests via `currentRequestCancelled` flag
- **No storage**: Images sent for inference only, never saved
- **Timer management**: Only active in idle state, invalidated before state transitions
- **Privacy**: No personal/face data storage; API key hardcoded for demo (use secure proxy in production)

## API Request Structure

OpenAI Vision API (`POST /v1/chat/completions`):
- Model: Toggleable between `gpt-4o` and `gpt-4o-mini`
- Input: base64 JPEG (quality 0.75) + system/user prompts
- Two response schemas:
  - **Advice request**: `{ "utterance": string (max 30 chars) }`
  - **Check request**: `{ "status": "ok" | "not_yet", "message": string }`
- Timeout: 30 seconds
- Max tokens: 50

Check requests are lenient—any visible improvement or attempt counts as "ok".

See photo_coach_spec.md:69-94 and OpenAIService.swift for complete request format.

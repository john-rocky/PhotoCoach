# Repository Guidelines

## Project Structure & Module Organization
- `PhotoCoach/` holds the SwiftUI app: capture logic in `CameraManager.swift`, orchestration in `CoachCoordinator.swift`, AI calls in `OpenAIService.swift`, text-to-speech in `TTSManager.swift`, and UI shells in `ContentView.swift`/`PhotoCoachApp.swift`.
- Shared assets live in `PhotoCoach/Assets.xcassets`; keep new image sets grouped by feature.
- High-level product context sits in `photo_coach_spec.md`; coordination tips from prior agents are in `CLAUDE.md`. Read both before changing flows.

## Build, Test, and Development Commands
- `xed PhotoCoach.xcodeproj`: open the workspace in Xcode with the correct schemes already configured.
- `xcodebuild -scheme PhotoCoach -destination 'platform=iOS Simulator,name=iPhone 15' clean build`: CI-friendly build that surfaces compiler warnings as failures.
- `xcodebuild test -scheme PhotoCoach -destination 'platform=iOS Simulator,name=iPhone 15'`: run unit/UI tests once they exist; prefer the same destination the team uses to keep screenshots reproducible.

## Coding Style & Naming Conventions
- Follow standard Swift style: 4-space indentation, `UpperCamelCase` for types, `lowerCamelCase` for properties/methods, and enum cases in singular form.
- Keep view structs lightweight; move orchestration into coordinators/managers as in the existing files.
- When adding helpers, co-locate them with their feature module and document non-obvious behavior with a brief `///` doc comment.

## Testing Guidelines
- Target `PhotoCoachTests` for unit coverage (create the target if missing) and model camera/AI behavior with dependency-injected fakes.
- Name tests `<Type>Tests` and methods `test_<Scenario>_<Expectation>` for quick `xcodebuild test` filtering.
- Aim for coverage on OpenAI prompt construction, advice rotation logic, and camera authorization edge cases before shipping.

## Commit & Pull Request Guidelines
- Commit history favors short, imperative titles (`fix ui`, `main code`). Follow that format and keep the first line <50 chars.
- Each PR should summarize intent, list Simulator/device validation, include before/after visuals when UI changes occur, and link any tasks or issues.

## Security & Configuration Tips
- Replace the hardcoded OpenAI key in `ContentView.swift` with secure storage (per-user `.xcconfig` or Keychain) before distributing builds.
- Never commit new secrets or service responses; sanitize logs before attaching them to issues.

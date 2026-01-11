# Mantra Player (ID: B9C16)

## Overview
Personal iOS 16+ SwiftUI app that plays a mantra audio file on repeat, optionally plays a background music track at the same time, counts completed mantra playthroughs, and keeps playing in the background. Counts persist until the user explicitly resets them.

## Features
- Import audio from Files (mp3/m4a/wav via `UIDocumentPicker`)
- Optional background music (BGM) imported from Files and played simultaneously
- Adjustable BGM volume (slider in the main screen)
- Background playback using `AVAudioSession` + UIBackgroundModes (`audio`)
- Looping with per-loop completion counting and immediate restart
- Persisted count and audio metadata in `UserDefaults` (never auto-resets)
- Reset count with confirmation; missing file alert without dropping the counter

## Build & Run
1. Open `xcode_pjt/MantraPlayer/MantraPlayer.xcodeproj` in Xcode.
2. Select the `MantraPlayer` scheme and an iOS 16+ simulator or device.
3. Run. First launch will prompt you to pick an audio file.

## Usage
- **Select audio**: Tap “Select audio from Files” to import; replaces any previous file.
- **Select BGM (optional)**: Tap “Select BGM from Files” to import; use “Clear BGM” to disable.
- **BGM volume**: Use the “BGM volume” slider to adjust the background track volume (0–100%).
- **Play/Pause**: Toggles playback. Playback continues in background.
- **BGM behavior**: Starts/stops together with the mantra.
- **Counter**: Increments only after a full playthrough completes.
- **Reset**: Tap “Reset count” → confirm. Counter resets to 0; file stays.
- **Missing file**: If the sandbox copy is deleted, you’ll see an alert; re-import to continue (counter is retained).

## Testing
Run unit + UI tests from Xcode or CLI:
```bash
xcodebuild -project xcode_pjt/MantraPlayer/MantraPlayer.xcodeproj \
  -scheme MantraPlayer \
  -destination 'platform=iOS Simulator,name=iPhone 15' test
```

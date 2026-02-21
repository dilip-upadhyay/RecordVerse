# RecordVerse 🎬

A high-performance native iOS screen recorder built with **SwiftUI**, **ReplayKit**, and **AVFoundation**.

## Features

- 📱 **Screen Recording** — In-app capture using `RPScreenRecorder` with H.264 video + AAC audio
- 🎙️ **Microphone toggle** — Include or exclude mic audio per recording
- ⏱️ **Live timer** — Real-time `MM:SS` display while recording
- 🎨 **Premium dark UI** — Animated pulsing record button, status badge, smooth transitions
- 📂 **Recordings gallery** — Browse saved clips with duration, file size, and date
- 🗑️ **Swipe to delete** — Remove recordings from disk
- 📤 **Share** — Export via native share sheet
- 🖥️ **Simulator support** — Synthetic gradient video generated when running on Simulator

## Requirements

- Xcode 16+
- iOS 18.0+
- iPhone 12 or newer (for real device recording)

## Setup

1. Clone the repo
2. Open `RecordVerse.xcodeproj`
3. In **Signing & Capabilities** → select your **Development Team**
4. Run on a real device for full screen recording

## Architecture

```
RecordVerse/
├── RecordVerseApp.swift          # App entry point
├── ContentView.swift             # Root TabView (Record + Recordings)
├── ScreenRecorder.swift          # ReplayKit + AVAssetWriter engine
├── RecordingSession.swift        # Model for saved recordings
├── RecordingControlsView.swift   # Record/Stop UI
└── RecordingsListView.swift      # Gallery with share & delete
```

## Tech Stack

| Layer | Technology |
|---|---|
| UI | SwiftUI |
| Screen Capture | ReplayKit (`RPScreenRecorder`) |
| Video Writing | AVFoundation (`AVAssetWriter`) |
| State Management | `ObservableObject` + `@Published` |
| Threading | Dedicated serial `DispatchQueue` |

## License

MIT

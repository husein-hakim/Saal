# Saal-Open-Wispr-Flow
An open-source, fully local alternative to Wispr Flow.

Current features:

- Local speech-to-text using whisper.cpp

- Local text rewriting using Qwen + llama.cpp

- Clipboard integration

- No cloud APIs

- No data leaves the device

Pipeline:

Microphone

→ Whisper

→ Qwen Rewrite

→ Clipboard

Roadmap:

- SwiftUI desktop app

- Global hotkey

- Real-time transcription

- VAD

- On-device optimization

## macOS app

The first native macOS version lives at:

`app/mac/SaalOpenWisprFlow/`

Open `app/mac/SaalOpenWisprFlow/SaalOpenWisprFlow.xcodeproj` in Xcode and run the `SaalOpenWisprFlow` scheme.

The app keeps the existing local CLI pipeline:

- `engine/whisper.cpp/build/bin/whisper-cli`
- `engine/llama.cpp/build/bin/llama-completion`
- `engine/whisper.cpp/models/ggml-base.en.bin`
- `models/qwen2.5-1.5b-instruct-q4_k_m.gguf`

You can override those paths from the app's Settings window. See `app/mac/SaalOpenWisprFlow/README.md` for details.

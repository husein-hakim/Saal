# Saal

[![CI](https://github.com/husein-hakim/Saal/actions/workflows/ci.yml/badge.svg)](https://github.com/husein-hakim/Saal/actions/workflows/ci.yml)

**Local dictation for macOS. Hold a key, speak, and the text appears where your cursor is.
Nothing leaves your Mac and nothing is kept.**

<!-- Demo GIF goes here. -->

- Speech recognition with [whisper.cpp](https://github.com/ggml-org/whisper.cpp) runs inside the app, on Metal.
- Text cleanup with [llama.cpp](https://github.com/ggml-org/llama.cpp) and Qwen2.5-1.5B runs inside the app. It edits the transcript (punctuation, filler, false starts) and never answers it; a guardrail falls back to the raw transcript if an edit changes too much.
- No network calls after the models are downloaded. No cloud APIs. No accounts.
- Audio is held in memory only for the length of one dictation. It is never written to disk.
- Silent recordings are dropped before they reach the model, so you never get "Thank you." pasted from silence.

> **Status: v0.1 in progress.** Dictation with on-device cleanup works. Benchmarks, accuracy evaluation
> and the signed DMG are next. See [docs/PROJECT_BRIEF.md](docs/PROJECT_BRIEF.md).

## How it works

```
 hold Right ⌥ ─▶ AVAudioEngine ─▶ 16 kHz mono buffer (RAM only)
                                          │
                                          ▼
                              speech gate (energy, noise floor)
                              silent? ─▶ stop, paste nothing
                                          │
                                          ▼
                              whisper.cpp  large-v3-turbo q5_0 (in-process, Metal, beam 5)
                                          │
                                          ▼
                              hallucination filter
                                          │
                                          ▼
                     Qwen2.5-1.5B cleanup + guardrail ─▶ fall back to raw text
                                          │
                                          ▼
                 paste at cursor (⌘V), then restore your clipboard
```

## Build from source

Requirements: an Apple silicon Mac on macOS 14 or later, and Xcode 16 or later.

```bash
git clone https://github.com/husein-hakim/Saal.git
```

```bash
cd Saal && ./scripts/fetch-models.sh
```

```bash
open app/Saal.xcodeproj
```

Then press ⌘R in Xcode.

- `fetch-models.sh` downloads about 1.7 GB to `~/Library/Application Support/Saal/Models` and checks each
  file's SHA-256 against [`models.json`](Packages/SaalCore/Sources/SaalCore/Resources/models.json).
  It resumes interrupted downloads and is safe to re-run. Pass `--all` for the optional tiny/small
  Whisper models, or set `SAAL_MODELS_DIR` to use another folder.
- Xcode fetches the whisper.cpp and llama.cpp engines as prebuilt, checksum-pinned xcframeworks through
  Swift Package Manager. There are no submodules, and nothing to compile with CMake.

On first launch, Saal asks for two permissions:

| Permission | Why |
|---|---|
| Microphone | To hear you while you hold the dictation key. |
| Accessibility | To detect the hold of a modifier key, and to paste into the focused app. Without it, Saal copies the text to the clipboard and you paste it yourself. |

The default key is **hold Right ⌥ (Option)**. You can change it in Settings, including a toggle mode and
key combinations like ⌃⌥Space.

## Repository layout

```
app/                     Xcode project for the menu bar app (UI, state, windows)
Packages/SaalCore/
  Sources/WhisperEngine  Swift actor around whisper.cpp
  Sources/LlamaEngine    Swift actor around llama.cpp
  Sources/SaalCore       pipeline, speech gate, transcript filter, audio capture, model store
  Sources/SaalMac        hotkey, text insertion, permissions (AppKit)
  Tests/                 unit tests, plus engine tests that run when models are installed
scripts/                 fetch-models.sh; legacy/ holds the v0 CLI scripts used as a baseline
docs/PROJECT_BRIEF.md    architecture, decisions, evaluation plan
```

## Tests

```bash
cd Packages/SaalCore && swift test
```

The engine integration tests run only when the default models are installed.

To compare speech models on your own recordings, using the same pipeline the app runs:

```bash
cd Packages/SaalCore && swift run -c release saal-bench --model whisper-base.en --model whisper-large-v3-turbo-q5_0 ~/path/to/clip.wav
```

## License

MIT

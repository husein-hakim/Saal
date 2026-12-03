# Saal Open Wispr Flow macOS

Native macOS menu bar / notch companion app for the local Saal dictation pipeline.

## First Milestone

- Click the black notch pill to start recording.
- Click it again to stop.
- The app saves a local WAV recording, runs `whisper.cpp`, rewrites the transcript with `llama.cpp` + Qwen, then copies the final text to the clipboard.
- Option + Space is registered as the default global hotkey.

No cloud APIs are used. Audio and text stay on the device.

## Build

1. Open `app/mac/SaalOpenWisprFlow/SaalOpenWisprFlow.xcodeproj` in Xcode.
2. Select the `SaalOpenWisprFlow` scheme.
3. Build and run.
4. Allow microphone access when macOS asks.

The app is an accessory app, so it appears in the menu bar instead of the Dock.

## Local Pipeline Paths

By default, relative paths resolve from the repository root:

- Whisper binary: `engine/whisper.cpp/build/bin/whisper-cli`
- Whisper model: `engine/whisper.cpp/models/ggml-base.en.bin`
- Llama completion binary: `engine/llama.cpp/build/bin/llama-completion`
- Rewrite model: `models/qwen2.5-1.5b-instruct-q4_k_m.gguf`

Open the app's Settings window to override these values. Absolute paths and `~` are supported.

If the app cannot find the repo root, set absolute paths in Settings.

When building from this Xcode project, the app also receives a build-time `SaalRepoRoot` hint that points three directories above the project folder. This lets Debug builds launched from Xcode find the repo even though the app itself runs from DerivedData.

## Notes

- Recordings and run artifacts are written to `~/Library/Application Support/SaalOpenWisprFlow/Runs`.
- The latest rewritten text is also written to `latest-final.txt` in that folder for debugging.
- Newer `llama.cpp` builds use `llama-cli` for interactive chat. This app uses `llama-completion` for the non-interactive rewrite step so it behaves like the original CLI pipeline.
- The existing CLI remains at `app/cli/transcribe.sh`.

## Debugging Output

Use the menu bar item:

- `Show Debug Output` shows the latest Whisper raw transcript beside the latest Qwen rewrite.
- `Reveal Last Run Folder` opens the folder containing `recording.wav`, `raw.txt`, `final.txt`, `rewrite-prompt.txt`, and `rewrite-stderr.log`.

This is the easiest way to tell whether a wording change came from Whisper or from the rewrite model.

If Qwen shortens long dictation, raise `Max output tokens` in Settings. The default is `1024`.

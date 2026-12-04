// swift-tools-version: 6.0
//
// SaalCore: everything the dictation pipeline does, with no UI.
// The app, the SaalBench tool and the tests all link this package, so benchmarks
// measure the same code that ships.
//
// The two inference engines are prebuilt, pinned xcframeworks published by the
// upstream projects. Each one bundles its own copy of ggml, so each is wrapped
// in its own target and imported `internal`ly: no file ever sees both C APIs.

import PackageDescription

let package = Package(
    name: "SaalCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SaalCore", targets: ["SaalCore"]),
        .library(name: "SaalMac", targets: ["SaalMac"]),
        .executable(name: "saal-bench", targets: ["SaalBench"]),
    ],
    targets: [
        // whisper.cpp release b5907 (tagged v1.9.6)
        .binaryTarget(
            name: "whisper",
            url: "https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-b5907-xcframework.zip",
            checksum: "2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c"
        ),
        // llama.cpp release b12948
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b12948/llama-b12948-xcframework.zip",
            checksum: "7f1127307e60a6186505e5a33db7918e1f1d9ea98d82397fcbe8dd927b8a751b"
        ),

        // Speech-to-text: Swift wrapper around whisper.cpp.
        .target(name: "WhisperEngine", dependencies: ["whisper"]),

        // Text cleanup LLM: Swift wrapper around llama.cpp.
        .target(name: "LlamaEngine", dependencies: ["llama"]),

        // Pipeline logic: audio capture, speech gate, model store, orchestration.
        // Resources/models.json is the single model manifest (also read by
        // scripts/fetch-models.sh).
        .target(
            name: "SaalCore",
            dependencies: ["WhisperEngine", "LlamaEngine"],
            resources: [.copy("Resources/models.json")]
        ),

        // macOS integration: push-to-talk hotkey, paste insertion, permissions.
        .target(name: "SaalMac", dependencies: ["SaalCore"]),

        // Command-line benchmark: runs the real pipeline over audio files.
        .executableTarget(name: "SaalBench", dependencies: ["SaalCore"]),

        .testTarget(name: "SaalCoreTests", dependencies: ["SaalCore"]),
    ],
    swiftLanguageModes: [.v6]
)

import AppKit
import Combine
import SaalCore
import SaalMac

/// What the pill and menu show.
enum DictationState: Equatable {
    case loading
    case needsModels
    case idle
    case recording(startedAt: Date)
    case transcribing
    case inserted(TextInserter.Result)
    case noSpeech
    case error(String)

    var isBusy: Bool {
        switch self {
        case .loading, .transcribing: true
        default: false
        }
    }
}

/// Coordinates the app: hotkey events in, pipeline work, text out.
///
/// Everything here runs on the main actor and only *awaits* the heavy work, which
/// lives in actors inside SaalCore — the UI never blocks on inference.
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published private(set) var state: DictationState = .loading
    @Published private(set) var hotkeyWarning: String?
    @Published private(set) var hotkey = HotkeyConfiguration.load()
    /// Live, because macOS gives no callback when the user flips the switch in
    /// System Settings (and a menu bar app never "becomes active" to re-check).
    @Published private(set) var accessibilityGranted = Permissions.accessibility == .granted

    /// Last result, kept in memory only for the debug window. Never written to disk.
    @Published private(set) var lastTranscript = ""
    @Published private(set) var lastTimings: StageTimings?
    @Published private(set) var lastAudioSeconds: Double = 0
    @Published private(set) var lastRawTranscript = ""
    @Published private(set) var lastCleanup: CleanupReport?

    /// Run the cleanup LLM after Whisper. Stored as a preference (not content).
    @Published var cleanupEnabled = UserDefaults.standard.object(forKey: "cleanupEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(cleanupEnabled, forKey: "cleanupEnabled") }
    }

    let modelStore: ModelStore?
    let meter = LevelMeter()
    private var pipeline: DictationPipeline?
    private let capture = AudioCapture()
    private let inserter = TextInserter()
    private var hotkeyService: HotkeyService?
    private var processing: Task<Void, Never>?
    private var resetToIdle: Task<Void, Never>?
    private var permissionWatch: Task<Void, Never>?

    private init() {
        modelStore = (try? ModelManifest.bundled()).map { ModelStore(manifest: $0) }
    }

    // MARK: - Launch

    func launch() {
        hotkeyService = HotkeyService(configuration: hotkey) { [weak self] event in
            self?.handle(event)
        }
        registerHotkey()
        LegacyDataCleanup.offerIfNeeded()

        Task {
            if Permissions.microphone == .notDetermined { _ = await Permissions.requestMicrophone() }
            if Permissions.accessibility != .granted { Permissions.promptForAccessibility() }
        }
        watchAccessibility()
        loadModels()
    }

    /// Polls the Accessibility grant: every second while it is missing, every few
    /// seconds once granted (to notice if it is turned off). `AXIsProcessTrusted`
    /// is a cheap local check.
    private func watchAccessibility() {
        permissionWatch?.cancel()
        permissionWatch = Task { [weak self] in
            while !Task.isCancelled {
                let granted = Permissions.accessibility == .granted
                guard let self else { return }
                if granted != accessibilityGranted {
                    accessibilityGranted = granted
                    refreshPermissions()
                }
                try? await Task.sleep(for: .seconds(granted ? 5 : 1))
            }
        }
    }

    func loadModels() {
        guard let modelStore, modelStore.missingDefaultModels().isEmpty else {
            state = .needsModels
            return
        }
        state = .loading
        Task {
            do {
                pipeline = try await DictationPipeline.load(store: modelStore)
                state = .idle
            } catch {
                state = .error(error.localizedDescription)
            }
        }
    }

    // MARK: - Hotkey

    func updateHotkey(_ configuration: HotkeyConfiguration) {
        hotkey = configuration
        configuration.save()
        registerHotkey()
    }

    /// Re-checks after the user grants Accessibility in System Settings.
    func refreshPermissions() {
        registerHotkey()
        objectWillChange.send()
    }

    private func registerHotkey() {
        do {
            try hotkeyService?.register(hotkey)
            hotkeyWarning = nil
        } catch {
            hotkeyWarning = error.localizedDescription
        }
    }

    /// Menu item / pill click: acts like a toggle regardless of mode.
    func toggleFromUI() {
        hotkeyService?.manualToggle()
    }

    // MARK: - Dictation flow

    private func handle(_ event: HotkeyService.Event) {
        switch event {
        case .start: startRecording()
        case .finish: finishRecording()
        case .cancel: cancelRecording()
        }
    }

    private func startRecording() {
        guard pipeline != nil, !state.isBusy else { return }
        if case .recording = state { return }
        resetToIdle?.cancel()

        guard Permissions.microphone == .granted else {
            show(.error(AudioCaptureError.microphonePermissionDenied.localizedDescription))
            Permissions.openMicrophoneSettings()
            return
        }
        do {
            try capture.start()
            state = .recording(startedAt: Date())
            meter.start { [capture] in capture.level }
        } catch {
            show(.error(error.localizedDescription))
        }
    }

    private func finishRecording() {
        guard case .recording = state, let pipeline else { return }
        let samples = capture.stop()
        meter.stop()
        state = .transcribing

        processing = Task {
            do {
                let result = try await pipeline.process(samples, cleanup: cleanupEnabled)
                lastTimings = result.timings
                lastAudioSeconds = result.audioSeconds
                lastRawTranscript = result.rawTranscript
                lastCleanup = result.cleanup

                switch result.outcome {
                case .text(let text):
                    lastTranscript = text
                    show(.inserted(await inserter.insert(text)))
                case .noSpeech, .emptyTranscript:
                    show(.noSpeech)
                }
            } catch is CancellationError {
                state = .idle
            } catch {
                show(.error(error.localizedDescription))
            }
        }
    }

    private func cancelRecording() {
        guard case .recording = state else { return }
        capture.cancel()
        meter.stop()
        state = .idle
    }

    /// Shows a transient state, then returns to idle.
    private func show(_ transient: DictationState) {
        state = transient
        resetToIdle?.cancel()
        let seconds: Double = switch transient {
        case .error, .inserted(.copiedOnly): 5
        default: 1.4
        }
        resetToIdle = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            if state == transient { state = .idle }
        }
    }
}

/// Recent microphone levels for the island's bars, sampled at 20 Hz while recording.
/// Separate from AppState so 20 updates a second only redraw the bars.
@MainActor
final class LevelMeter: ObservableObject {
    static let barCount = 5
    @Published private(set) var levels = [CGFloat](repeating: 0, count: barCount)
    private var sampling: Task<Void, Never>?

    func start(reading: @escaping @Sendable () -> Float) {
        stop()
        sampling = Task { [weak self] in
            while !Task.isCancelled {
                self?.push(CGFloat(reading()))
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    func stop() {
        sampling?.cancel()
        sampling = nil
        levels = [CGFloat](repeating: 0, count: Self.barCount)
    }

    private func push(_ level: CGFloat) {
        levels.removeFirst()
        levels.append(level)
    }
}

import AppKit
import SaalMac
import SwiftUI

/// Size of the camera notch on the screen the island lives on. On a Mac without
/// a notch, a notch-sized area under the top edge stands in for it.
struct NotchGeometry: Equatable {
    var notchSize: CGSize
    var hasNotch: Bool

    @MainActor
    static func of(_ screen: NSScreen) -> NotchGeometry {
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return NotchGeometry(notchSize: CGSize(width: width, height: top), hasNotch: true)
        }
        let menuBar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        return NotchGeometry(notchSize: CGSize(width: 160, height: menuBar), hasNotch: false)
    }
}

/// State the window controller shares with the view: where the notch is, whether
/// the pointer is over the island, and how big the island currently is (for
/// deciding which clicks it should catch).
@MainActor
final class IslandModel: ObservableObject {
    @Published var geometry: NotchGeometry
    @Published var isHovering = false
    var islandSize: CGSize = .zero

    init(geometry: NotchGeometry) { self.geometry = geometry }
}

/// The notch "island": a black shape that grows out of the camera notch.
///
/// - Hidden: exactly the notch, so it disappears into it.
/// - Compact: grows sideways, with an icon on each side of the notch
///   (live mic bars and a timer while you talk, a spinner, then a check).
/// - Expanded: drops down to explain something (a missing permission, an error),
///   or to show the last dictation when you point at the notch.
struct NotchIslandView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var model: IslandModel

    private enum Mode: Equatable { case hidden, compact, expanded }

    private let wing: CGFloat = 66
    private let earRadius: CGFloat = 8

    var body: some View {
        let size = islandSize
        VStack(spacing: 0) {
            topRow
                .frame(height: notch.height)
            if mode == .expanded {
                ExpandedBody(appState: appState)
                    .padding(.horizontal, earRadius + 20)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(
            NotchShape(
                topRadius: earRadius,
                bottomRadius: mode == .expanded ? 22 : min(12, notch.height / 2.4)
            )
            .fill(Color.black)
        )
        .clipShape(NotchShape(topRadius: earRadius, bottomRadius: mode == .expanded ? 22 : min(12, notch.height / 2.4)))
        .shadow(color: .black.opacity(mode == .hidden ? 0 : 0.35), radius: 10, y: 4)
        .opacity(mode == .hidden && !model.geometry.hasNotch ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: mode)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: size)
        .onChange(of: size, initial: true) { _, newSize in model.islandSize = newSize }
    }

    // MARK: Layout

    private var notch: CGSize { model.geometry.notchSize }

    private var mode: Mode {
        switch appState.state {
        case .error, .needsModels, .inserted(.copiedOnly):
            return .expanded
        case .recording, .transcribing:
            return .compact
        case .loading, .inserted(.pasted), .noSpeech:
            return model.isHovering ? .expanded : .compact
        case .idle:
            if model.isHovering { return .expanded }
            return appState.accessibilityGranted ? .hidden : .compact
        }
    }

    private var islandSize: CGSize {
        switch mode {
        case .hidden:
            CGSize(width: notch.width + earRadius * 2, height: notch.height)
        case .compact:
            CGSize(width: notch.width + wing * 2 + earRadius * 2, height: notch.height)
        case .expanded:
            CGSize(width: max(notch.width + wing * 2, 400) + earRadius * 2, height: notch.height + 92)
        }
    }

    @ViewBuilder private var topRow: some View {
        if mode == .hidden {
            Color.clear
        } else {
            HStack(spacing: 0) {
                leftWing.frame(width: wing - 8, alignment: .leading)
                Spacer(minLength: notch.width)
                rightWing.frame(width: wing - 8, alignment: .trailing)
            }
            .padding(.horizontal, earRadius + 14)
            .transition(.opacity)
        }
    }

    @ViewBuilder private var leftWing: some View {
        if case .recording = appState.state {
            LevelBars(meter: appState.meter)
        } else {
            Mascot()
        }
    }

    @ViewBuilder private var rightWing: some View {
        switch appState.state {
        case .recording(let startedAt):
            RecordingTimer(startedAt: startedAt)
        case .transcribing, .loading:
            ProgressView().controlSize(.small).tint(.white).scaleEffect(0.8)
        case .inserted(.pasted):
            Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.green)
        case .inserted(.copiedOnly):
            Image(systemName: "doc.on.clipboard.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
        case .noSpeech:
            Image(systemName: "waveform.slash").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
        case .error, .needsModels:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(.orange)
        case .idle:
            Circle()
                .fill(appState.accessibilityGranted ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
        }
    }
}

// MARK: - Expanded content

private struct ExpandedBody: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch appState.state {
            case .inserted(.copiedOnly(.noAccessibility)):
                Title("Copied. Press ⌘V to paste.")
                Detail("Allow \(Permissions.accessibilityName) so Saal can paste for you.")
                Spacer(minLength: 0)
                ActionButton("Open \(Permissions.accessibilityName) Settings", action: Permissions.openAccessibilitySettings)
            case .inserted(.copiedOnly(.secureInputActive)):
                Title("Copied. Press ⌘V to paste.")
                Detail("This field blocks typed input, so Saal didn't paste into it.")
            case .needsModels:
                Title("Models are missing")
                Detail("Run scripts/fetch-models.sh, then check again.")
                Spacer(minLength: 0)
                ActionButton("Check Again") { appState.loadModels() }
            case .error(let message):
                Title("Something went wrong")
                Detail(message)
            case .loading:
                Title("Loading models…")
                Detail("Whisper and Qwen are warming up on your Mac.")
            default:
                if !appState.accessibilityGranted {
                    Title("Saal can't paste yet")
                    Detail("Allow \(Permissions.accessibilityName) so Saal can see the dictation key and paste where your cursor is.")
                    Spacer(minLength: 0)
                    ActionButton("Open \(Permissions.accessibilityName) Settings", action: Permissions.openAccessibilitySettings)
                } else {
                    Title("Hold \(appState.hotkey.trigger.displayName) and speak")
                    if appState.lastTranscript.isEmpty {
                        Detail("Release to paste. Audio stays in memory and is never saved.")
                    } else {
                        Detail("Last: \u{201C}\(appState.lastTranscript)\u{201D}")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct Title: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
    }
}

private struct Detail: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.62)).lineLimit(2)
    }
}

private struct ActionButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Wing content

/// Saal's mark: the Arabic letter seen (س), on a mint-to-blue disc.
private struct Mascot: View {
    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [Color(red: 0.33, green: 0.95, blue: 0.72), Color(red: 0.22, green: 0.52, blue: 1)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            Text("س")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(.black.opacity(0.8))
                .offset(y: -1)
        }
        .frame(width: 20, height: 20)
    }
}

private struct LevelBars: View {
    @ObservedObject var meter: LevelMeter

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<LevelMeter.barCount, id: \.self) { index in
                Capsule()
                    .fill(Color.white)
                    .frame(width: 3, height: 4 + meter.levels[index] * 14)
            }
        }
        .frame(height: 18)
        .animation(.easeOut(duration: 0.08), value: meter.levels)
    }
}

private struct RecordingTimer: View {
    let startedAt: Date

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(startedAt)))
            HStack(spacing: 5) {
                Circle().fill(Color.red).frame(width: 6, height: 6)
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
    }
}

// MARK: - Shape

/// The island outline: flat top flush with the screen edge, small outward curves
/// ("ears") where it meets the top so it reads as part of the bezel, and rounded
/// bottom corners. Both radii animate.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = topRadius
        let bottom = max(0, min(bottomRadius, rect.height - top, rect.width / 2 - top))
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top),
            control: CGPoint(x: rect.minX + top, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - top, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

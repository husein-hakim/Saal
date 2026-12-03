import SwiftUI

struct NotchPillView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Button {
            appState.toggleDictation()
        } label: {
            HStack(spacing: 14) {
                MascotView()
                Divider()
                    .frame(height: 26)
                    .overlay(Color.white.opacity(0.12))
                StatusIndicatorView(state: appState.dictationState)
            }
            .padding(.horizontal, 16)
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.black)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(borderColor, lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(helpText)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.dictationState)
    }

    private var width: CGFloat {
        switch appState.dictationState {
        case .error:
            return 292
        default:
            return 232
        }
    }

    private var height: CGFloat { 54 }

    private var borderColor: Color {
        switch appState.dictationState {
        case .recording:
            return .red.opacity(0.55)
        case .copied:
            return .green.opacity(0.5)
        case .error:
            return .orange.opacity(0.65)
        default:
            return .white.opacity(0.1)
        }
    }

    private var helpText: String {
        switch appState.dictationState {
        case .recording:
            return "Stop dictation"
        case .transcribing, .rewriting:
            return "Working locally"
        default:
            return "Start dictation"
        }
    }
}

private struct MascotView: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.33, green: 0.95, blue: 0.72), Color(red: 0.22, green: 0.52, blue: 1)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Text("س")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.black.opacity(0.78))
        }
        .frame(width: 30, height: 30)
    }
}

private struct StatusIndicatorView: View {
    let state: DictationState

    var body: some View {
        Group {
            switch state {
            case .idle:
                ReadyIndicator()
            case .recording(let startedAt):
                RecordingIndicator(startedAt: startedAt)
            case .transcribing:
                BusyIndicator(title: "Listening")
            case .rewriting:
                BusyIndicator(title: "Polishing")
            case .copied:
                Label("Copied", systemImage: "checkmark")
                    .foregroundStyle(.green)
                    .font(.system(size: 13, weight: .semibold))
            case .error(let message):
                Label(shortError(message), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shortError(_ message: String) -> String {
        if message.count <= 28 {
            return message
        }
        return String(message.prefix(25)) + "..."
    }
}

private struct ReadyIndicator: View {
    var body: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
            Text("Ready")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
        }
    }
}

private struct RecordingIndicator: View {
    let startedAt: Date
    @State private var animate = false

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 1)) { context in
            HStack(spacing: 9) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 10, height: 10)
                    .scaleEffect(animate ? 1.35 : 0.82)
                    .opacity(animate ? 0.6 : 1)
                    .animation(.easeInOut(duration: 0.72).repeatForever(autoreverses: true), value: animate)
                Text(elapsedText(now: context.date))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
        .onAppear { animate = true }
    }

    private func elapsedText(now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(startedAt)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct BusyIndicator: View {
    let title: String

    var body: some View {
        HStack(spacing: 9) {
            ProgressView()
                .controlSize(.small)
                .tint(.white)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.84))
        }
    }
}

import SaalMac
import SwiftUI

/// The small black pill at the top of the screen that shows what Saal is doing.
struct NotchPillView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Button { appState.toggleFromUI() } label: {
            HStack(spacing: 14) {
                MascotView()
                Divider()
                    .frame(height: 26)
                    .overlay(Color.white.opacity(0.12))
                StatusView(state: appState.state)
            }
            .padding(.horizontal, 16)
            .frame(width: width, height: 54)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(borderColor, lineWidth: 1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Hold \(appState.hotkey.trigger.displayName) to dictate, or click")
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.state)
    }

    private var width: CGFloat {
        switch appState.state {
        case .error, .needsModels: 300
        default: 232
        }
    }

    private var borderColor: Color {
        switch appState.state {
        case .recording: .red.opacity(0.55)
        case .inserted: .green.opacity(0.5)
        case .error, .needsModels: .orange.opacity(0.65)
        default: .white.opacity(0.1)
        }
    }
}

private struct MascotView: View {
    var body: some View {
        ZStack {
            Circle().fill(
                LinearGradient(
                    colors: [Color(red: 0.33, green: 0.95, blue: 0.72), Color(red: 0.22, green: 0.52, blue: 1)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            Text("س")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(.black.opacity(0.78))
        }
        .frame(width: 30, height: 30)
    }
}

private struct StatusView: View {
    let state: DictationState

    var body: some View {
        Group {
            switch state {
            case .loading: Busy(title: "Loading models")
            case .needsModels: Warning(text: "Run fetch-models.sh")
            case .idle: Ready()
            case .recording(let startedAt): Recording(startedAt: startedAt)
            case .transcribing: Busy(title: "Transcribing")
            case .inserted(.pasted): Done(text: "Inserted", symbol: "checkmark")
            case .inserted(.copiedOnly(.noAccessibility)): Done(text: "Copied · enable Accessibility", symbol: "doc.on.clipboard")
            case .inserted(.copiedOnly(.secureInputActive)): Done(text: "Copied · secure field", symbol: "lock")
            case .noSpeech: Done(text: "No speech heard", symbol: "ear", color: .white.opacity(0.7))
            case .error(let message): Warning(text: message)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Ready: View {
    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(Color.green).frame(width: 8, height: 8)
            Text("Ready").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.82))
        }
    }
}

private struct Recording: View {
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
                let seconds = max(0, Int(context.date.timeIntervalSince(startedAt)))
                Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
        }
        .onAppear { animate = true }
    }
}

private struct Busy: View {
    let title: String
    var body: some View {
        HStack(spacing: 9) {
            ProgressView().controlSize(.small).tint(.white)
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.84))
        }
    }
}

private struct Done: View {
    let text: String
    let symbol: String
    var color: Color = .green
    var body: some View {
        Label(text, systemImage: symbol)
            .foregroundStyle(color)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
    }
}

private struct Warning: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

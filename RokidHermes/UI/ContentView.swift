import SwiftUI

struct ContentView: View {

    @StateObject private var vm = HermesViewModel()
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()

                VStack(spacing: 0) {
                    // ── Connection + state card ───────────────────────────────
                    ConnectionCard(vm: vm)
                        .padding(.horizontal)
                        .padding(.top)

                    // ── Last exchange ─────────────────────────────────────────
                    if !vm.lastQuestion.isEmpty || !vm.lastAnswer.isEmpty {
                        ExchangeCard(question: vm.lastQuestion, answer: vm.lastAnswer)
                            .padding(.horizontal)
                            .padding(.top, 12)
                    }

                    Spacer()

                    // ── Controls ──────────────────────────────────────────────
                    ControlBar(vm: vm)
                        .padding(.horizontal)
                        .padding(.bottom, 24)
                }
            }
            .navigationTitle("Rokid Hermes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(vm: vm)
            }
        }
    }
}

// ── Connection + state card ───────────────────────────────────────────────────

private struct ConnectionCard: View {
    @ObservedObject var vm: HermesViewModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                StateOrb(appState: vm.appState)
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.appState.label).font(.headline)
                    Text(vm.appState.subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !vm.sessionId.isEmpty {
                HStack {
                    Image(systemName: "link").font(.caption2).foregroundStyle(.secondary)
                    Text("Session \(vm.sessionId.prefix(8))…")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if !vm.partialTranscript.isEmpty {
                HStack {
                    Text(""\(vm.partialTranscript)"")
                        .font(.subheadline).foregroundStyle(.secondary).italic()
                        .lineLimit(2).truncationMode(.tail)
                    Spacer()
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

// ── Animated state orb ────────────────────────────────────────────────────────

private struct StateOrb: View {
    let appState: AppState
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.25))
                .frame(width: 52, height: 52)
                .scaleEffect(pulse ? 1.25 : 1.0)
                .animation(
                    pulses ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .default,
                    value: pulse
                )
            Circle().fill(color).frame(width: 28, height: 28)
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
        }
        .onAppear   { if pulses { pulse = true } }
        .onChange(of: appState) { _, _ in pulse = pulses }
    }

    private var color: Color {
        switch appState {
        case .permissionRequired:          return .orange
        case .disconnected, .connecting:   return .gray
        case .idle:                        return .gray
        case .listening:                   return .green
        case .processing:                  return .blue
        case .speaking:                    return .purple
        case .error:                       return .red
        }
    }
    private var icon: String {
        switch appState {
        case .permissionRequired:   return "lock.fill"
        case .disconnected:         return "wifi.slash"
        case .connecting:           return "arrow.triangle.2.circlepath"
        case .idle:                 return "pause.fill"
        case .listening:            return "mic.fill"
        case .processing:           return "cpu"
        case .speaking:             return "speaker.wave.2.fill"
        case .error:                return "exclamationmark"
        }
    }
    private var pulses: Bool {
        switch appState {
        case .connecting, .listening, .processing, .speaking: return true
        default: return false
        }
    }
}

// ── Last exchange card ────────────────────────────────────────────────────────

private struct ExchangeCard: View {
    let question: String
    let answer:   String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !question.isEmpty {
                Label {
                    Text(question).font(.subheadline).lineLimit(3)
                } icon: {
                    Image(systemName: "person.fill").foregroundStyle(.blue).font(.caption)
                }
            }
            if !answer.isEmpty {
                Divider()
                Label {
                    Text(answer).font(.subheadline).foregroundStyle(.secondary).lineLimit(8)
                } icon: {
                    Image(systemName: "brain").foregroundStyle(.purple).font(.caption)
                }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

// ── Controls ──────────────────────────────────────────────────────────────────

private struct ControlBar: View {
    @ObservedObject var vm: HermesViewModel

    var body: some View {
        VStack(spacing: 12) {
            // Mute / unmute
            Button { vm.toggleMute() } label: {
                Label(vm.isMuted ? "Unmute" : "Mute",
                      systemImage: vm.isMuted ? "mic.slash.fill" : "mic.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(vm.isMuted ? .orange : .green)
            .controlSize(.large)

            HStack(spacing: 12) {
                // Reconnect
                if case .disconnected = vm.appState {
                    Button { vm.reconnect() } label: {
                        Label("Reconnect", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
    }
}

// ── AppState display helpers ──────────────────────────────────────────────────

extension AppState {
    var label: String {
        switch self {
        case .permissionRequired:   return "Permissions needed"
        case .disconnected:         return "Disconnected"
        case .connecting:           return "Connecting…"
        case .idle:                 return "Paused"
        case .listening:            return "Listening…"
        case .processing:           return "Thinking…"
        case .speaking:             return "Speaking"
        case .error:                return "Error"
        }
    }
    var subtitle: String {
        switch self {
        case .permissionRequired:   return "Open Settings to grant mic & speech access"
        case .disconnected:         return "Tap Reconnect or check server address in Settings"
        case .connecting:           return "Connecting to Hermes Agent…"
        case .idle:                 return "Tap Unmute to resume"
        case .listening:            return "Say something to your glasses"
        case .processing:           return "Hermes is thinking…"
        case .speaking:             return "Playing response through glasses"
        case .error(let msg):       return msg
        }
    }
}

#Preview { ContentView() }

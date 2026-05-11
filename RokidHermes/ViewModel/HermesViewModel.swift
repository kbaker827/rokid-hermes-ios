import Foundation
import Combine

// ── State machine ─────────────────────────────────────────────────────────────

enum AppState: Equatable {
    case permissionRequired     // mic/speech not granted
    case disconnected           // WebSocket not connected
    case connecting             // TCP + ACP handshake in progress
    case idle                   // connected but muted
    case listening              // mic active
    case processing             // prompt sent, waiting for response
    case speaking               // TTS playing
    case error(String)
}

// ── ViewModel ─────────────────────────────────────────────────────────────────

@MainActor
final class HermesViewModel: ObservableObject {

    // ── Published state ───────────────────────────────────────────────────────
    @Published var appState:          AppState = .permissionRequired
    @Published var partialTranscript: String   = ""
    @Published var lastQuestion:      String   = ""
    @Published var lastAnswer:        String   = ""
    @Published var sessionId:         String   = ""
    @Published var isMuted:           Bool     = false

    // ── Persisted settings ────────────────────────────────────────────────────
    let prefs = HermesPrefs()

    // ── Core components ───────────────────────────────────────────────────────
    let listener    = SpeechListener()
    let synthesizer = SpeechSynthesizer()
    private var hermesClient: HermesClient!

    // Accumulate streaming chunks into a full response
    private var streamBuffer = ""

    // ── Init ──────────────────────────────────────────────────────────────────

    init() {
        hermesClient = HermesClient(prefs: prefs)
        wireCallbacks()
        Task { await requestPermissionsAndConnect() }
    }

    // ── Permissions + auto-connect ────────────────────────────────────────────

    private func requestPermissionsAndConnect() async {
        let (mic, speech) = await SpeechListener.requestPermissions()
        if mic && speech {
            appState = .connecting
            hermesClient.connect()
        } else {
            appState = .permissionRequired
        }
    }

    // ── Wire all callbacks ────────────────────────────────────────────────────

    private func wireCallbacks() {

        // ── Hermes connection events ──────────────────────────────────────────
        hermesClient.onConnected = { [weak self] in
            self?.appState = .connecting   // still waiting for session handshake
        }

        hermesClient.onDisconnected = { [weak self] _ in
            guard let self else { return }
            self.listener.stop()
            self.appState = .disconnected
        }

        hermesClient.onReady = { [weak self] sid in
            guard let self else { return }
            self.sessionId = sid
            if !self.isMuted { self.startListeningLoop() }
            else             { self.appState = .idle }
        }

        hermesClient.onAgentChunk = { [weak self] chunk in
            guard let self else { return }
            self.streamBuffer += chunk
        }

        hermesClient.onPromptDone = { [weak self] _ in
            guard let self else { return }
            let text = self.streamBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            self.streamBuffer   = ""
            self.lastAnswer     = text
            self.appState       = .speaking
            self.synthesizer.speak(text)
        }

        hermesClient.onError = { [weak self] msg in
            self?.appState = .error(msg)
        }

        // ── Speech listener ───────────────────────────────────────────────────
        listener.onFinalTranscript = { [weak self] text in
            self?.handleTranscript(text)
        }
        listener.onError = { [weak self] msg in
            guard let self else { return }
            if self.listener.partialTranscript.isEmpty && !self.isMuted {
                self.startListeningLoop()
            } else {
                self.appState = .error(msg)
            }
        }

        // ── TTS finished → restart listening ──────────────────────────────────
        synthesizer.onFinished = { [weak self] in
            guard let self, !self.isMuted else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.startListeningLoop()
            }
        }
    }

    // ── Loop control ──────────────────────────────────────────────────────────

    func startListeningLoop() {
        guard !isMuted, hermesClient.isConnected else {
            appState = isMuted ? .idle : .disconnected
            return
        }
        appState = .listening
        listener.start()
    }

    func stopEverything() {
        listener.stop()
        synthesizer.stop()
        hermesClient.cancelPrompt()
        appState = .idle
    }

    func toggleMute() {
        isMuted = !isMuted
        if isMuted { stopEverything() } else { startListeningLoop() }
    }

    func reconnect() {
        appState = .connecting
        hermesClient.connect()
    }

    func clearSession() {
        prefs.savedSessionId = ""
        sessionId = ""
    }

    // ── Transcript → Hermes ───────────────────────────────────────────────────

    private func handleTranscript(_ text: String) {
        lastQuestion      = text
        partialTranscript = ""
        appState          = .processing
        streamBuffer      = ""
        hermesClient.sendPrompt(text)
    }
}

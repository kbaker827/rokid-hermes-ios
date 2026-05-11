import Foundation

/// WebSocket client for the Hermes ACP server.
///
/// Uses `URLSessionWebSocketTask` — no third-party dependencies.
///
/// Lifecycle:
///  1. `connect()` → opens WebSocket, sends `initialize`
///  2. Server responds → client sends `resume_session` or `new_session`
///  3. Server confirms session → `onReady` fires
///  4. `sendPrompt(_:)` → streams `agentChunk` events → `onPromptDone`
///  5. Auto-reconnects with exponential back-off on failure.
///
/// All callbacks arrive on the **main thread**.
final class HermesClient: NSObject {

    // ── Callbacks ─────────────────────────────────────────────────────────────
    var onConnected:   (() -> Void)?
    var onDisconnected: ((String) -> Void)?
    var onReady:       ((String) -> Void)?      // sessionId
    var onAgentChunk:  ((String) -> Void)?
    var onPromptDone:  ((String) -> Void)?      // stopReason
    var onError:       ((String) -> Void)?

    private let prefs: HermesPrefs

    private var urlSession: URLSession?
    private var task: URLSessionWebSocketTask?
    private var shouldReconnect = false
    private var reconnectDelay: TimeInterval = 3.0
    private var seq = 0
    @MainActor private var sessionId = ""

    init(prefs: HermesPrefs) {
        self.prefs = prefs
    }

    // ── Public API ────────────────────────────────────────────────────────────

    func connect() {
        shouldReconnect = true
        reconnectDelay  = 3.0
        Task { @MainActor in
            sessionId = prefs.savedSessionId
            attemptConnect()
        }
    }

    func disconnect() {
        shouldReconnect = false
        task?.cancel(with: .normalClosure, reason: nil)
        task       = nil
        urlSession = nil
    }

    func sendPrompt(_ text: String) {
        Task { @MainActor in
            guard !sessionId.isEmpty else { onError?("No active session"); return }
            seq += 1
            send(HermesProtocol.buildPrompt(id: seq, text: text, sessionId: sessionId))
        }
    }

    func cancelPrompt() {
        Task { @MainActor in
            guard !sessionId.isEmpty else { return }
            seq += 1
            send(HermesProtocol.buildCancel(id: seq, sessionId: sessionId))
        }
    }

    var isConnected: Bool { task?.state == .running }

    // ── Internal ──────────────────────────────────────────────────────────────

    @MainActor
    private func attemptConnect() {
        guard shouldReconnect else { return }
        guard let url = URL(string: prefs.wsURL) else {
            onError?("Invalid URL: \(prefs.wsURL)")
            return
        }

        // Each connection attempt gets a fresh session so old delegates don't fire.
        let config    = URLSessionConfiguration.default
        let session   = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        urlSession    = session
        task          = session.webSocketTask(with: url)
        task?.resume()
        receiveNext()
    }

    @MainActor
    private func receiveNext() {
        task?.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let msg):
                switch msg {
                case .string(let text): self.handleMessage(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) { self.handleMessage(text) }
                @unknown default: break
                }
                self.receiveNext()
            case .failure(let error):
                let reason = error.localizedDescription
                self.onDisconnected?(reason)
                self.task       = nil
                self.urlSession = nil
                self.scheduleReconnect()
            }
        }
    }

    @MainActor
    private func handleMessage(_ json: String) {
        guard let msg = parseHermesMessage(json) else { return }

        switch msg {
        case .initialized:
            seq += 1
            if !sessionId.isEmpty {
                send(HermesProtocol.buildResumeSession(id: seq, sessionId: sessionId))
            } else {
                send(HermesProtocol.buildNewSession(id: seq))
            }

        case .sessionReady(_, let sid):
            sessionId = sid
            prefs.savedSessionId = sid
            onReady?(sid)

        case .agentChunk(let content):
            onAgentChunk?(content)

        case .promptResult(_, let stopReason):
            onPromptDone?(stopReason)

        case .errorResponse(_, _, let message):
            onError?(message)
            // Session invalid → request a fresh one
            if message.lowercased().contains("session") {
                sessionId = ""
                prefs.savedSessionId = ""
                seq += 1
                send(HermesProtocol.buildNewSession(id: seq))
            }

        case .unknown:
            break
        }
    }

    @MainActor
    private func send(_ json: String) {
        task?.send(.string(json)) { [weak self] error in
            if let error {
                self?.onError?("Send error: \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    private func scheduleReconnect() {
        guard shouldReconnect else { return }
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, 30.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.attemptConnect()
        }
    }
}

// ── URLSessionWebSocketDelegate ───────────────────────────────────────────────

extension HermesClient: URLSessionWebSocketDelegate {

    func urlSession(_ session: URLSession,
                    webSocketTask: URLSessionWebSocketTask,
                    didOpenWithProtocol protocol: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.reconnectDelay = 3.0
            self.onConnected?()
            self.seq += 1
            self.send(HermesProtocol.buildInitialize(id: self.seq))
        }
    }

    func urlSession(_ session: URLSession,
                    webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
                    reason: Data?) {
        let msg = reason.flatMap { String(data: $0, encoding: .utf8) } ?? "closed"
        DispatchQueue.main.async { [weak self] in
            self?.onDisconnected?(msg)
            self?.task       = nil
            self?.urlSession = nil
            self?.scheduleReconnect()
        }
    }
}

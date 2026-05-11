import Foundation

/// Thin UserDefaults wrapper for all Hermes + ElevenLabs settings.
final class HermesPrefs {

    private let ud = UserDefaults.standard

    // ── Hermes connection ─────────────────────────────────────────────────────
    var host: String {
        get { ud.string(forKey: "hermes_host") ?? "192.168.1.100" }
        set { ud.set(newValue, forKey: "hermes_host") }
    }
    var port: Int {
        get { let v = ud.integer(forKey: "hermes_port"); return v > 0 ? v : 7778 }
        set { ud.set(newValue, forKey: "hermes_port") }
    }
    /// Derived WebSocket URL.
    var wsURL: String { "ws://\(host):\(port)" }

    // ── ACP session ───────────────────────────────────────────────────────────
    var savedSessionId: String {
        get { ud.string(forKey: "hermes_session_id") ?? "" }
        set { ud.set(newValue, forKey: "hermes_session_id") }
    }

    // ── ElevenLabs ────────────────────────────────────────────────────────────
    var elevenLabsKey: String {
        get { ud.string(forKey: "apikey_elevenlabs") ?? "" }
        set { ud.set(newValue, forKey: "apikey_elevenlabs") }
    }
    var voiceId: String {
        get { ud.string(forKey: "elevenlabs_voice_id") ?? ElevenLabsClient.defaultVoiceId }
        set { ud.set(newValue, forKey: "elevenlabs_voice_id") }
    }
}

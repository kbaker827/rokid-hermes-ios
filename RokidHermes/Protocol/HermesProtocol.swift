import Foundation

// ---------------------------------------------------------------------------
// ACP (Agent Client Protocol) — JSON-RPC 2.0
//
// Handshake:
//   1. Client  → initialize       (announce client + protocol version)
//   2. Server  → result           (server capabilities)
//   3. Client  → resume_session   (if savedSessionId is non-empty)
//            OR new_session        (fresh start)
//   4. Server  → result           (session_id confirmed)
//
// Conversation:
//   5. Client  → prompt           (user speech transcript)
//   6. Server  → notifications/message  (agent_message_chunk × N)
//   7. Server  → result           (stop_reason when stream ends)
//   8. Repeat from 5.
// ---------------------------------------------------------------------------

// ── Outbound builders ─────────────────────────────────────────────────────────

enum HermesProtocol {

    static let protocolVersion = "0.13.0"

    static func buildInitialize(id: Int) -> String {
        rpc(id: id, method: "initialize", params: [
            "protocol_version": protocolVersion,
            "client_info": ["name": "Rokid Hermes iOS", "version": "1.0"]
        ])
    }

    static func buildNewSession(id: Int) -> String {
        rpc(id: id, method: "new_session", params: [:])
    }

    static func buildResumeSession(id: Int, sessionId: String) -> String {
        rpc(id: id, method: "resume_session", params: ["session_id": sessionId])
    }

    static func buildPrompt(id: Int, text: String, sessionId: String) -> String {
        rpc(id: id, method: "prompt", params: [
            "session_id": sessionId,
            "prompt": ["type": "text", "text": text]
        ])
    }

    static func buildCancel(id: Int, sessionId: String) -> String {
        rpc(id: id, method: "cancel", params: ["session_id": sessionId])
    }

    // ─────────────────────────────────────────────────────────────────────────

    private static func rpc(id: Int, method: String, params: [String: Any]) -> String {
        let obj: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        let data = try? JSONSerialization.data(withJSONObject: obj)
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

// ── Inbound message types ─────────────────────────────────────────────────────

enum HermesMessage {
    case agentChunk(content: String)
    case promptResult(id: Int, stopReason: String)
    case sessionReady(id: Int, sessionId: String)
    case initialized(id: Int)
    case errorResponse(id: Int?, code: Int, message: String)
    case unknown(String)
}

func parseHermesMessage(_ json: String) -> HermesMessage? {
    guard let data = json.data(using: .utf8),
          let obj  = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }

    let id = obj["id"] as? Int

    // Error
    if let err = obj["error"] as? [String: Any] {
        return .errorResponse(
            id:      id,
            code:    err["code"]    as? Int    ?? -1,
            message: err["message"] as? String ?? "Unknown error"
        )
    }

    // Notification (streaming event — no id)
    if let method = obj["method"] as? String {
        let params = obj["params"] as? [String: Any] ?? [:]
        switch method {
        case "notifications/message":
            let type_ = params["type"] as? String ?? ""
            switch type_ {
            case "agent_message_chunk":
                let content = params["content"] as? String ?? ""
                return .agentChunk(content: content)
            default:
                return .unknown(json)
            }
        default:
            return .unknown(json)
        }
    }

    // Result
    if let result = obj["result"], let id {
        let r = result as? [String: Any] ?? [:]
        if let sid = r["session_id"] as? String  { return .sessionReady(id: id, sessionId: sid) }
        if let sr  = r["stop_reason"] as? String  { return .promptResult(id: id, stopReason: sr) }
        if r["protocol_version"] != nil            { return .initialized(id: id) }
        return .initialized(id: id) // generic success
    }

    return .unknown(json)
}

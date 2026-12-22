# Rokid Hermes iOS

[![Buy Me a Coffee](https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png)](https://buymeacoffee.com/goofoo)

An iOS voice client for [Nous Research Hermes Agent](https://github.com/NousResearch/hermes-agent) on **Rokid Style** glasses — speak to the glasses mic, get Hermes responses spoken back through the glasses speakers.

```
Glasses mic
    ↓  Bluetooth
SpeechListener (SFSpeechRecognizer)
    ↓  transcript
HermesClient  ────── ACP JSON-RPC 2.0 / WebSocket ──────▶  Hermes Agent (server)
    ↑  streaming chunks                                           ↓
SpeechSynthesizer (ElevenLabs or AVSpeechSynthesizer)  ◀──  full response
    ↓  audio
Glasses speakers
```

No buttons, no screen interaction. Just talk.

---

## How it works

1. App connects to your Hermes server over WebSocket using the **ACP protocol**
2. Sends `initialize` → `resume_session` (or `new_session`) handshake
3. Glasses mic captures speech → 1.8s silence fires transcript as a `prompt`
4. Server streams `agent_message_chunk` events back
5. When stream ends, full response is spoken through glasses via ElevenLabs (or device TTS)
6. Listening resumes automatically 0.5s after TTS finishes

---

## Requirements

- iPhone running **iOS 17+**
- Xcode 15+
- **Rokid Style** glasses paired via Bluetooth
- A running **Hermes Agent** instance accessible over your network
- *(Optional)* ElevenLabs API key for neural TTS voices

---

## Server setup

Hermes uses **ACP (Agent Client Protocol)** — JSON-RPC 2.0. To expose it over WebSocket:

```bash
pip install hermes-agent

# Start Hermes ACP server with WebSocket transport (port 7778)
python -m acp_adapter.entry --transport websocket --port 7778
```

The app connects to `ws://<host>:7778` by default.

---

## Setup

1. Clone and open `RokidHermes.xcodeproj` in Xcode 15+
2. Set your development team in Signing & Capabilities
3. Build to a **real iPhone** (Bluetooth + speech recognition require a physical device)
4. Grant microphone and speech recognition permissions when prompted
5. Tap **Settings** (gear icon):
   - Set **Host** to your Hermes server's IP
   - Set **Port** (default `7778`)
   - *(Optional)* Add an ElevenLabs key and pick a voice
6. Put on the glasses and start talking

---

## Project structure

```
RokidHermes/
├── App/
│   ├── RokidHermesApp.swift       @main entry point
│   └── Info.plist                 Permissions + local network + background audio
├── Protocol/
│   ├── HermesProtocol.swift       ACP JSON-RPC builders + inbound message parser
│   ├── HermesClient.swift         URLSessionWebSocketTask ACP client + auto-reconnect
│   └── HermesPrefs.swift          UserDefaults wrapper (host, port, session, ElevenLabs)
├── ViewModel/
│   └── HermesViewModel.swift      AppState machine + always-on voice loop
├── Audio/
│   ├── SpeechListener.swift       BT mic → SFSpeechRecognizer, 1.8s silence detection
│   └── SpeechSynthesizer.swift    ElevenLabs or AVSpeechSynthesizer → BT speakers
├── Network/
│   └── ElevenLabsClient.swift     ElevenLabs TTS synthesis + voice list fetching
└── UI/
    ├── ContentView.swift          Connection status, last Q&A, mute/reconnect controls
    └── SettingsView.swift         Host, port, session, ElevenLabs voice picker
```

---

## ACP Protocol

| Direction | Method | Purpose |
|-----------|--------|---------|
| → Server | `initialize` | Announce client, negotiate protocol version |
| → Server | `new_session` | Start a fresh conversation |
| → Server | `resume_session` | Restore a previous session |
| → Server | `prompt` | Send user voice transcript |
| → Server | `cancel` | Cancel an in-flight prompt |
| ← Server | `notifications/message` | Streaming `agent_message_chunk` events |
| ← Server | result (to `prompt`) | `stop_reason` when stream ends |
| ← Server | result (to session) | `session_id` confirmed |

Session IDs persist in `UserDefaults` and are automatically resumed on reconnect. If the server rejects the saved session, a new one is created transparently.

---

## TTS

Uses the same two-tier system as Rokid Style AI:
- **ElevenLabs** (when API key set) — neural TTS via `eleven_turbo_v2`, voice chosen from your full ElevenLabs voice catalogue
- **AVSpeechSynthesizer** — free on-device fallback, no key required

---

## License

MIT

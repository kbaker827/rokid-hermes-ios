import SwiftUI

struct SettingsView: View {
    @ObservedObject var vm: HermesViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var host: String = ""
    @State private var port: String = ""

    var body: some View {
        NavigationStack {
            Form {

                // ── Hermes connection ──────────────────────────────────────
                Section {
                    HStack {
                        Text("Host")
                        Spacer()
                        TextField("192.168.1.100", text: $host)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                    }
                    HStack {
                        Text("Port")
                        Spacer()
                        TextField("7778", text: $port)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                    }
                } header: {
                    Text("Hermes Server")
                } footer: {
                    Text("The app connects to ws://\(host.isEmpty ? vm.prefs.host : host):\(port.isEmpty ? "\(vm.prefs.port)" : port) — make sure your Hermes ACP server is reachable at this address.")
                }

                // ── Session ────────────────────────────────────────────────
                Section {
                    if vm.sessionId.isEmpty {
                        Text("No active session").foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Session ID") {
                            Text(vm.sessionId.prefix(16) + "…")
                                .foregroundStyle(.secondary)
                                .font(.caption.monospaced())
                        }
                    }
                    Button("Clear saved session") {
                        vm.clearSession()
                    }
                    .foregroundStyle(.red)
                } header: {
                    Text("Session")
                } footer: {
                    Text("Sessions are persisted across restarts. Clear to force a new session on next connect.")
                }

                // ── Voice (TTS) ───────────────────────────────────────────
                ElevenLabsSection()

                // ── About ──────────────────────────────────────────────────
                Section("About") {
                    LabeledContent("App",    value: "Rokid Hermes")
                    LabeledContent("Version", value: "1.0")
                    LabeledContent("Protocol", value: "ACP JSON-RPC 2.0")
                    LabeledContent("Device",  value: "Rokid Style Glasses")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") { saveAndDismiss() }
                        .fontWeight(.semibold)
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                host = vm.prefs.host
                port = "\(vm.prefs.port)"
            }
        }
    }

    private func saveAndDismiss() {
        vm.prefs.host = host.trimmingCharacters(in: .whitespaces)
        vm.prefs.port = Int(port) ?? 7778
        dismiss()
    }
}

// ── ElevenLabs section (key + voice picker) ───────────────────────────────────

private struct ElevenLabsSection: View {

    private let elOrange = Color(red: 0.98, green: 0.47, blue: 0.22)

    @State private var keyText:         String            = ""
    @State private var isRevealed:      Bool              = false
    @State private var voices:          [ElevenLabsVoice] = []
    @State private var selectedVoiceId: String            = ElevenLabsClient.defaultVoiceId
    @State private var loadState:       LoadState         = .idle

    private enum LoadState { case idle, loading, loaded, failed(String) }
    private var hasKey: Bool { !keyText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Section {
            // API key row
            HStack(spacing: 10) {
                Image(systemName: "waveform").foregroundStyle(elOrange).font(.caption)
                Group {
                    if isRevealed {
                        TextField("ElevenLabs API key", text: $keyText)
                            .font(.callout.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } else {
                        SecureField("ElevenLabs API key", text: $keyText)
                            .font(.callout)
                    }
                }
                .onChange(of: keyText) { _, new in
                    UserDefaults.standard.set(new, forKey: "apikey_elevenlabs")
                    if hasKey { loadVoices() } else { voices = []; loadState = .idle }
                }
                Button { isRevealed.toggle() } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary).font(.caption)
                }
                .buttonStyle(.plain)
            }

            // Voice picker
            if hasKey {
                switch loadState {
                case .idle:
                    EmptyView()
                case .loading:
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Loading voices…").font(.callout).foregroundStyle(.secondary)
                    }
                case .loaded:
                    Picker(selection: $selectedVoiceId) {
                        ForEach(voices) { v in Text(v.name).tag(v.voice_id) }
                    } label: {
                        Label("Voice", systemImage: "person.wave.2")
                    }
                    .pickerStyle(.menu)
                    .onChange(of: selectedVoiceId) { _, new in
                        UserDefaults.standard.set(new, forKey: ElevenLabsClient.voiceIdPref)
                    }
                case .failed(let msg):
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption)
                        Text(msg).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Retry") { loadVoices() }.font(.caption)
                    }
                }
            }

        } header: {
            Text("Voice (TTS)")
        } footer: {
            if hasKey {
                Text("Using ElevenLabs neural TTS. Falls back to on-device voice if unavailable.")
            } else {
                Text("Add an ElevenLabs key to use neural TTS through your glasses.")
            }
        }
        .onAppear {
            keyText         = UserDefaults.standard.string(forKey: "apikey_elevenlabs") ?? ""
            selectedVoiceId = UserDefaults.standard.string(forKey: ElevenLabsClient.voiceIdPref)
                              ?? ElevenLabsClient.defaultVoiceId
            if hasKey { loadVoices() }
        }
    }

    private func loadVoices() {
        let key = keyText.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return }
        loadState = .loading
        Task {
            do {
                let fetched = try await ElevenLabsClient.fetchVoices(apiKey: key)
                await MainActor.run {
                    voices = fetched
                    if !fetched.contains(where: { $0.voice_id == selectedVoiceId }),
                       let first = fetched.first {
                        selectedVoiceId = first.voice_id
                        UserDefaults.standard.set(first.voice_id, forKey: ElevenLabsClient.voiceIdPref)
                    }
                    loadState = .loaded
                }
            } catch {
                await MainActor.run { loadState = .failed(error.localizedDescription) }
            }
        }
    }
}

#Preview { SettingsView(vm: HermesViewModel()) }

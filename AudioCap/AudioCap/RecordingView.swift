import SwiftUI

@MainActor
struct RecordingView: View {
    let recorder: ProcessTapRecorder

    @State private var lastRecordingURL: URL?

    var body: some View {
        Section {
            HStack {
                if recorder.isRecording {
                    Button("Stop") {
                        recorder.stop()
                    }
                    .id("button")
                } else {
                    Button("Start") {
                        handlingErrors { try recorder.start() }
                    }
                    .id("button")

                    if let lastRecordingURL {
                        FileProxyView(url: lastRecordingURL)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            }
            .animation(.smooth, value: recorder.isRecording)
            .animation(.smooth, value: lastRecordingURL)
            .onChange(of: recorder.isRecording) { _, newValue in
                if !newValue { lastRecordingURL = recorder.fileURL }
            }
            
            // Transcription controls and status
            if !recorder.isRecording, let lastRecordingURL = lastRecordingURL {
                VStack(alignment: .leading, spacing: 8) {
                    // Manual transcription button
                    if case .idle = recorder.transcriptionStatus {
                        Button(action: {
                            Task {
                                await recorder.triggerTranscription(for: lastRecordingURL)
                            }
                        }) {
                            Label("Transcribe", systemImage: "waveform")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    
                    // Transcription status
                    if case .transcribing = recorder.transcriptionStatus {
                        HStack {
                            ProgressView()
                                .scaleEffect(0.7)
                            Text("Transcribing...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("(Check Logs tab for details)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    } else if case .completed(let transcriptURL) = recorder.transcriptionStatus, let transcriptURL = transcriptURL {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("Transcript saved")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            FileProxyView(url: transcriptURL)
                        }
                    } else if case .failed(let errorMsg) = recorder.transcriptionStatus {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text("Transcription failed")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            
                            if let errorMsg = errorMsg {
                                Text(errorMsg)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            
                            Text("Check Logs tab for details")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            
                            HStack(spacing: 8) {
                                Button("Retry Transcription") {
                                    Task {
                                        await recorder.triggerTranscription(for: lastRecordingURL)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        } header: {
            HStack {
                RecordingIndicator(appIcon: recorder.process.icon, isRecording: recorder.isRecording)

                Text(recorder.isRecording ? "Recording from \(recorder.process.name)" : "Ready to Record from \(recorder.process.name)")
                    .font(.headline)
                    .contentTransition(.identity)
            }
        }
    }

    private func handlingErrors(perform block: () throws -> Void) {
        do {
            try block()
        } catch {
            /// "handling" in the function name might not be entirely true 😅
            NSAlert(error: error).runModal()
        }
    }
}


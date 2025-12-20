import SwiftUI
import Foundation

struct MeetSession: Identifiable {
    let id: String
    let meetingID: String
    let dateTime: String
    let folderURL: URL
    let hasAudio: Bool
    let hasTranscript: Bool
    let hasMicAudio: Bool
}

@MainActor
struct MeetListView: View {
    @State private var sessions: [MeetSession] = []
    @State private var isLoading = true
    
    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Loading recordings...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if sessions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "folder.badge.questionmark")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("No meetings recorded yet")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("Start a Google Meet session to begin recording")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(groupedSessions.keys.sorted(by: >)) { meetingID in
                            Section {
                                ForEach(groupedSessions[meetingID] ?? []) { session in
                                    SessionRow(session: session)
                                }
                            } header: {
                                HStack {
                                    Text(meetingID)
                                        .font(.system(.headline, design: .monospaced))
                                    Spacer()
                                    Text("\(groupedSessions[meetingID]?.count ?? 0) session\(groupedSessions[meetingID]?.count ?? 0 == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.sidebar)
                }
            }
            .navigationTitle("Recorded Meetings")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: {
                        refreshSessions()
                    }) {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
            }
        }
        .task {
            refreshSessions()
        }
    }
    
    private struct SessionRow: View {
        let session: MeetSession
        
        var body: some View {
            Button(action: {
                NSWorkspace.shared.open(session.folderURL)
            }) {
                HStack(spacing: 12) {
                    // Status indicators - compact horizontal layout
                    HStack(spacing: 6) {
                        if session.hasAudio {
                            Image(systemName: "waveform")
                                .foregroundStyle(.blue)
                                .font(.caption2)
                        }
                        if session.hasMicAudio {
                            Image(systemName: "mic.fill")
                                .foregroundStyle(.green)
                                .font(.caption2)
                        }
                        if session.hasTranscript {
                            Image(systemName: "doc.text.fill")
                                .foregroundStyle(.purple)
                                .font(.caption2)
                        }
                    }
                    .frame(width: 50, alignment: .leading)
                    
                    // Session info
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.dateTime)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        
                        // Compact file indicators
                        HStack(spacing: 6) {
                            if session.hasAudio {
                                Text("Audio")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if session.hasMicAudio {
                                Text("Mic")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if session.hasTranscript {
                                Text("Text")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    
                    Spacer()
                    
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
    }
    
    private var groupedSessions: [String: [MeetSession]] {
        Dictionary(grouping: sessions) { $0.meetingID }
    }
    
    private func refreshSessions() {
        isLoading = true
        sessions = []
        
        Task {
            let baseURL = URL.applicationSupport
            var foundSessions: [MeetSession] = []
            
            guard let enumerator = FileManager.default.enumerator(
                at: baseURL,
                includingPropertiesForKeys: [.isDirectoryKey, .nameKey],
                options: [.skipsHiddenFiles]
            ) else {
                await MainActor.run {
                    isLoading = false
                }
                return
            }
            
            for case let url as URL in enumerator {
                guard let resourceValues = try? url.resourceValues(forKeys: [.isDirectoryKey, .nameKey]),
                      resourceValues.isDirectory == true else {
                    continue
                }
                
                let pathComponents = url.pathComponents
                guard pathComponents.count >= 2 else { continue }
                
                // Check if this is a meet_id/date_time structure
                let meetingID = pathComponents[pathComponents.count - 2]
                let dateTime = pathComponents[pathComponents.count - 1]
                
                // Validate meeting ID format (contains hyphens)
                guard meetingID.contains("-") else { continue }
                
                // Validate date_time format (contains underscore)
                guard dateTime.contains("_") else { continue }
                
                // Check for files in this session folder
                let audioFile = url.appendingPathComponent("audio.wav")
                let micFile = url.appendingPathComponent("mic.wav")
                let transcriptFile = url.appendingPathComponent("audio.txt")
                
                let hasAudio = FileManager.default.fileExists(atPath: audioFile.path)
                let hasMicAudio = FileManager.default.fileExists(atPath: micFile.path)
                let hasTranscript = FileManager.default.fileExists(atPath: transcriptFile.path)
                
                // Only include if at least one file exists
                if hasAudio || hasMicAudio || hasTranscript {
                    let session = MeetSession(
                        id: "\(meetingID)-\(dateTime)",
                        meetingID: meetingID,
                        dateTime: formatDateTime(dateTime),
                        folderURL: url,
                        hasAudio: hasAudio,
                        hasTranscript: hasTranscript,
                        hasMicAudio: hasMicAudio
                    )
                    foundSessions.append(session)
                }
            }
            
            // Sort by date/time (newest first)
            foundSessions.sort { $0.dateTime > $1.dateTime }
            
            await MainActor.run {
                sessions = foundSessions
                isLoading = false
            }
        }
    }
    
    private func formatDateTime(_ dateTimeString: String) -> String {
        // Convert "2024-01-15_14-30-45" to "Jan 15, 2024 at 2:30 PM"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        
        if let date = formatter.date(from: dateTimeString) {
            let displayFormatter = DateFormatter()
            displayFormatter.dateStyle = .medium
            displayFormatter.timeStyle = .short
            return displayFormatter.string(from: date)
        }
        
        return dateTimeString
    }
    
    private func openFolder(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

extension String: Identifiable {
    public var id: String { self }
}


import SwiftUI
import Foundation

@MainActor
struct LogsView: View {
    @State private var logContent: String = ""
    @State private var isLoading = false
    @State private var lastModified: Date?
    @State private var refreshTimer: Timer?
    
    private var logsFileURL: URL {
        // Store logs in the workspace root
        let workspaceRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("audiocap")
        return workspaceRoot.appendingPathComponent("logs.txt")
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Loading logs...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if logContent.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 48))
                            .foregroundStyle(.secondary)
                        Text("No logs yet")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("Logs will appear here when transcription runs")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(logContent)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Logs")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: {
                        loadLogs()
                    }) {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                
                ToolbarItem(placement: .automatic) {
                    Button(action: {
                        clearLogs()
                    }) {
                        Label("Clear", systemImage: "trash")
                    }
                }
                
                ToolbarItem(placement: .automatic) {
                    Button(action: {
                        openLogsFile()
                    }) {
                        Label("Open File", systemImage: "doc")
                    }
                }
            }
            .onAppear {
                loadLogs()
                startAutoRefresh()
            }
            .onDisappear {
                stopAutoRefresh()
            }
        }
    }
    
    private func loadLogs() {
        isLoading = true
        
        Task {
            let fileURL = logsFileURL
            
            // Create directory if it doesn't exist
            let directory = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            
            // Read logs file
            if FileManager.default.fileExists(atPath: fileURL.path) {
                if let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                    await MainActor.run {
                        logContent = content
                        if let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                           let modified = attributes[.modificationDate] as? Date {
                            lastModified = modified
                        }
                    }
                }
            } else {
                await MainActor.run {
                    logContent = ""
                    lastModified = nil
                }
            }
            
            await MainActor.run {
                isLoading = false
            }
        }
    }
    
    private func clearLogs() {
        let fileURL = logsFileURL
        try? FileManager.default.removeItem(at: fileURL)
        logContent = ""
        lastModified = nil
    }
    
    private func openLogsFile() {
        let fileURL = logsFileURL
        // Create file if it doesn't exist
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let directory = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? "".write(to: fileURL, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(fileURL)
    }
    
    private func startAutoRefresh() {
        // Refresh every 2 seconds to catch new logs
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            checkForUpdates()
        }
    }
    
    private func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
    
    private func checkForUpdates() {
        let fileURL = logsFileURL
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        
        if let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let modified = attributes[.modificationDate] as? Date {
            if let lastModified = lastModified, modified > lastModified {
                loadLogs()
            } else if lastModified == nil {
                loadLogs()
            }
        }
    }
}


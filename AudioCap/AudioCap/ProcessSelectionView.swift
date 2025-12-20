import SwiftUI
import Foundation

@MainActor
struct ProcessSelectionView: View {
    @State private var processController = AudioProcessController()
    @State private var tap: ProcessTap?
    @State private var recorder: ProcessTapRecorder?
    @State private var meetMonitor: GoogleMeetMonitor?

    @State private var autoMonitorEnabled = false
    @State private var isAutoRecording = false
    @State private var currentMeetingID: String?
    @State private var micRecordingProcess: Process?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Auto-monitoring toggle
                    Toggle("Auto-monitor Google Meet", isOn: $autoMonitorEnabled)
                        .onChange(of: autoMonitorEnabled) { oldValue, newValue in
                            if newValue {
                                startAutoMonitoring()
                            } else {
                                stopAutoMonitoring()
                            }
                        }
                    
                    if let monitor = meetMonitor, monitor.isMonitoring {
                        HStack {
                            if monitor.meetActive {
                                Label("Google Meet Active", systemImage: "video.fill")
                                    .foregroundStyle(.green)
                                if let browser = monitor.detectedBrowser {
                                    Text("(\(browser))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Label("Monitoring for Google Meet...", systemImage: "video")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                    }
                } header: {
                    Text("Source")
                }

                if let tap {
                    if let errorMessage = tap.errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                        }
                    } else if let recorder {
                        RecordingView(recorder: recorder)
                            .onChange(of: recorder.transcriptionStatus) { oldStatus, newStatus in
                                /// Create a new recorder when transcription completes or fails, so we're ready for the next recording
                                /// This ensures the old recorder (with its transcription) stays visible until transcription is done
                                switch (oldStatus, newStatus) {
                                case (.completed, _), (.failed, _):
                                    // Already in final state, no change needed
                                    break
                                case (_, .completed), (_, .failed):
                                    // Transcription just finished (completed or failed), create new recorder for next recording
                                    createRecorder()
                                default:
                                    // Still transcribing or idle, keep current recorder
                                    break
                                }
                            }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("AudioCap")
        }
    }

    private func setupRecording(for process: AudioProcess, meetingID: String? = nil) {
        let newTap = ProcessTap(process: process)
        self.tap = newTap
        newTap.activate()

        createRecorder(meetingID: meetingID)
    }

    private func createRecorder(meetingID: String? = nil) {
        guard let tap else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let dateString = dateFormatter.string(from: Date())
        
        let audioFileURL: URL
        if let meetingID = meetingID {
            // Nested folder structure: meet_id/date_time/audio.wav
            // Example: yqz-yzxa-wvk/2024-01-15_14-30-45/audio.wav
            let meetFolder = URL.applicationSupport.appendingPathComponent(meetingID, isDirectory: true)
            let sessionFolder = meetFolder.appendingPathComponent(dateString, isDirectory: true)
            
            // Create directories if they don't exist
            try? FileManager.default.createDirectory(at: sessionFolder, withIntermediateDirectories: true)
            
            audioFileURL = sessionFolder.appendingPathComponent("audio.wav")
        } else {
            // Fallback format if no meeting ID
            let filename = "\(tap.process.name)-\(dateString)"
            audioFileURL = URL.applicationSupport.appendingPathComponent(filename, conformingTo: .wav)
        }

        let newRecorder = ProcessTapRecorder(fileURL: audioFileURL, tap: tap)
        self.recorder = newRecorder
    }
    
    private func startAutoMonitoring() {
        processController.activate()
        let monitor = GoogleMeetMonitor(processController: processController)
        self.meetMonitor = monitor
        
        monitor.onMeetDetected = { process, meetingID in
            // Store the meeting ID for filename generation
            self.currentMeetingID = meetingID
            
            // Setup recording for the detected browser process with meeting ID
            self.setupRecording(for: process, meetingID: meetingID)
            
            // Start microphone recording (use same nested folder structure)
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let dateString = dateFormatter.string(from: Date())
            
            // Use same nested folder structure as system audio
            let meetFolder = URL.applicationSupport.appendingPathComponent(meetingID, isDirectory: true)
            let sessionFolder = meetFolder.appendingPathComponent(dateString, isDirectory: true)
            try? FileManager.default.createDirectory(at: sessionFolder, withIntermediateDirectories: true)
            let micFile = sessionFolder.appendingPathComponent("mic.wav")
            
            // Find record.py script (prioritize ~/audiocap/ for deployment)
            var scriptURL: URL?
            
            // 1. Check home directory/audiocap (standard deployment location)
            let homeDir = FileManager.default.homeDirectoryForCurrentUser
            let homeScript = homeDir.appendingPathComponent("audiocap/record.py")
            if FileManager.default.fileExists(atPath: homeScript.path) {
                scriptURL = homeScript
            } else {
                // 2. Check workspace root (parent of app bundle) - development location
                if let workspaceRoot = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("record.py") as URL?,
                   FileManager.default.fileExists(atPath: workspaceRoot.path) {
                    scriptURL = workspaceRoot
                } else {
                    // 3. Check current directory
                    let currentDir = FileManager.default.currentDirectoryPath
                    let currentDirScript = URL(fileURLWithPath: currentDir).appendingPathComponent("record.py")
                    if FileManager.default.fileExists(atPath: currentDirScript.path) {
                        scriptURL = currentDirScript
                    } else {
                        // 4. Check parent of current directory
                        let parentDir = URL(fileURLWithPath: currentDir).deletingLastPathComponent()
                        let parentScript = parentDir.appendingPathComponent("record.py")
                        if FileManager.default.fileExists(atPath: parentScript.path) {
                            scriptURL = parentScript
                        }
                    }
                }
            }
            
            guard let scriptURL = scriptURL else {
                print("⚠️ Could not find record.py script in any expected location")
                return
            }
            
            print("✅ Found record.py at: \(scriptURL.path)")
            
            // Use same venv detection as TranscriptionService
            let workspaceRoot = scriptURL.deletingLastPathComponent()
            let venvPython = workspaceRoot.appendingPathComponent("venv/bin/python3")
            let python = FileManager.default.fileExists(atPath: venvPython.path) ? venvPython : URL(fileURLWithPath: "/usr/bin/python3")
            
            let micProcess = Process()
            micProcess.executableURL = python
            micProcess.arguments = [scriptURL.path, micFile.path]
            
            // Set working directory to script location for log.txt
            micProcess.currentDirectoryURL = workspaceRoot
            
            // Set environment variables
            var environment = ProcessInfo.processInfo.environment
            environment["PYTHONUNBUFFERED"] = "1"
            micProcess.environment = environment
            
            do {
                try micProcess.run()
                self.micRecordingProcess = micProcess
                print("✅ Started microphone recording process")
                print("   Script: \(scriptURL.path)")
                print("   Python: \(python.path)")
                print("   Output: \(micFile.path)")
                print("   Working dir: \(workspaceRoot.path)")
            } catch {
                print("❌ Failed to start microphone recording: \(error)")
            }
            
            // Wait a moment for setup to complete, then auto-start recording
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
                if let recorder = self.recorder, !recorder.isRecording {
                    do {
                        try recorder.start()
                        self.isAutoRecording = true
                    } catch {
                        print("Failed to auto-start recording: \(error)")
                    }
                }
            }
        }
        
        monitor.onMeetEnded = {
            // Auto-stop recording
            if let recorder = self.recorder, recorder.isRecording {
                recorder.stop()
                self.isAutoRecording = false
            }
            // Stop microphone recording
            self.micRecordingProcess?.terminate()
            self.micRecordingProcess = nil
            // Clear meeting ID
            self.currentMeetingID = nil
        }
        
        monitor.startMonitoring()
    }
    
    private func stopAutoMonitoring() {
        meetMonitor?.stopMonitoring()
        
        // Stop recording if it was auto-started
        if isAutoRecording, let recorder = recorder, recorder.isRecording {
            recorder.stop()
            isAutoRecording = false
        }
        
        meetMonitor = nil
    }
}

extension URL {
    static var applicationSupport: URL {
        do {
            let appSupport = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            let subdir = appSupport.appending(path: "AudioCap", directoryHint: .isDirectory)
            if !FileManager.default.fileExists(atPath: subdir.path) {
                try FileManager.default.createDirectory(at: subdir, withIntermediateDirectories: true)
            }
            return subdir
        } catch {
            assertionFailure("Failed to get application support directory: \(error)")

            return FileManager.default.temporaryDirectory
        }
    }
}


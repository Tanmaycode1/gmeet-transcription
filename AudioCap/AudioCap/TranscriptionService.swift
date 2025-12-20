import Foundation
import OSLog

/// Service to transcribe audio files using the Python transcription script
@MainActor
final class TranscriptionService {
    
    private let logger = Logger(subsystem: kAppSubsystem, category: "TranscriptionService")
    
    static let shared = TranscriptionService()
    
    private init() {}
    
    /// Transcribe an audio file using the Python script
    /// - Parameters:
    ///   - audioFileURL: URL to the audio file to transcribe
    ///   - onTranscribing: Called when transcription starts
    ///   - completion: Called with the transcript file URL on success, or nil on failure
    func transcribe(
        audioFileURL: URL,
        onTranscribing: @escaping () -> Void = {},
        onLog: @escaping (String) -> Void = { _ in },
        completion: @escaping (URL?) -> Void
    ) {
        // Find the Python script (should be in the same directory as the app or in a known location)
        guard let scriptURL = findTranscriptionScript() else {
            let errorMsg = "❌ Could not find transcribe_audio.py"
            logger.error("Could not find transcription script (transcribe_audio.py)")
            onLog(errorMsg)
            onLog("Searched in:")
            onLog("- Current directory: \(FileManager.default.currentDirectoryPath)")
            onLog("- App bundle directory: \(Bundle.main.bundleURL.deletingLastPathComponent().path)")
            completion(nil)
            return
        }
        
        logger.info("Found transcription script: \(scriptURL.path)")
        onLog("✅ Found script: \(scriptURL.lastPathComponent)")
        logger.info("Starting transcription for \(audioFileURL.lastPathComponent)")
        onLog("🎙️ Starting transcription...")
        
        // Notify that transcription is starting
        Task { @MainActor in
            onTranscribing()
        }
        
        // Run transcription in background
        Task {
            let result = await runTranscription(
                scriptURL: scriptURL,
                audioFileURL: audioFileURL,
                onLog: onLog
            )
            await MainActor.run {
                completion(result)
            }
        }
    }
    
    private func findTranscriptionScript() -> URL? {
        // Try to find transcribe_audio.py first (standalone script)
        // Then fall back to app.py locations
        
        // 1. Check current working directory (where app was launched from)
        let currentDir = FileManager.default.currentDirectoryPath
        let currentDirScript = URL(fileURLWithPath: currentDir).appendingPathComponent("transcribe_audio.py")
        if FileManager.default.fileExists(atPath: currentDirScript.path) {
            logger.info("Found transcribe_audio.py in current directory: \(currentDir)")
            return currentDirScript
        }
        
        // 2. Check parent of current directory (workspace root)
        let parentDir = URL(fileURLWithPath: currentDir).deletingLastPathComponent()
        let parentScript = parentDir.appendingPathComponent("transcribe_audio.py")
        if FileManager.default.fileExists(atPath: parentScript.path) {
            logger.info("Found transcribe_audio.py in parent directory: \(parentDir.path)")
            return parentScript
        }
        
        // 3. Check home directory/audiocap
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        let homeScript = homeDir.appendingPathComponent("audiocap/transcribe_audio.py")
        if FileManager.default.fileExists(atPath: homeScript.path) {
            logger.info("Found transcribe_audio.py in home directory: \(homeScript.path)")
            return homeScript
        }
        
        // 4. Same directory as the app bundle
        if let appBundle = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("transcribe_audio.py") as URL?,
           FileManager.default.fileExists(atPath: appBundle.path) {
            logger.info("Found transcribe_audio.py next to app bundle")
            return appBundle
        }
        
        // 5. Parent directory of app bundle (workspace root)
        if let workspaceRoot2 = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("transcribe_audio.py") as URL?,
           FileManager.default.fileExists(atPath: workspaceRoot2.path) {
            logger.info("Found transcribe_audio.py in workspace root")
            return workspaceRoot2
        }
        
        logger.error("Could not find transcribe_audio.py in any expected location")
        return nil
    }
    
    private func runTranscription(scriptURL: URL, audioFileURL: URL, onLog: @escaping (String) -> Void) async -> URL? {
        return await withCheckedContinuation { continuation in
            let process = Process()
            
            // Find venv directory
            let workspaceRoot = scriptURL.deletingLastPathComponent()
            let venvPython = workspaceRoot.appendingPathComponent("venv/bin/python3")
            
            // Use venv python if available, otherwise system python
            if FileManager.default.fileExists(atPath: venvPython.path) {
                process.executableURL = venvPython
                onLog("🐍 Using venv: \(venvPython.path)")
            } else {
                process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                onLog("⚠️ venv not found, using system python")
            }
            
            // Direct call to transcribe_audio.py script
            process.arguments = [scriptURL.path, audioFileURL.path]
            
            // Set environment variables
            var environment = ProcessInfo.processInfo.environment
            environment["PYTHONUNBUFFERED"] = "1"
            process.environment = environment
            
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            
            // Monitor output for status updates
            let fileHandle = pipe.fileHandleForReading
            var outputBuffer = Data()
            
            fileHandle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { return }
                
                outputBuffer.append(data)
                // Output monitoring removed - no diarization status to track
            }
            
            process.terminationHandler = { process in
                fileHandle.readabilityHandler = nil
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                
                if process.terminationStatus == 0 {
                    // Save transcript in same folder as audio file
                    // For nested structure: meet_id/date_time/audio.wav -> meet_id/date_time/audio.txt
                    let transcriptURL = audioFileURL.deletingPathExtension().appendingPathExtension("txt")
                    
                    if FileManager.default.fileExists(atPath: transcriptURL.path) {
                        self.logger.info("Transcription completed: \(transcriptURL.lastPathComponent)")
                        continuation.resume(returning: transcriptURL)
                    } else {
                        // Fallback: check for old naming conventions
                        let baseName = audioFileURL.deletingPathExtension().lastPathComponent
                        let folder = audioFileURL.deletingLastPathComponent()
                        
                        // Try old naming: {basename}.txt
                        let oldNameTranscript = folder.appendingPathComponent("\(baseName).txt")
                        if FileManager.default.fileExists(atPath: oldNameTranscript.path) {
                            continuation.resume(returning: oldNameTranscript)
                        } else {
                            // Try transcript.txt
                            let transcriptTxt = folder.appendingPathComponent("transcript.txt")
                            if FileManager.default.fileExists(atPath: transcriptTxt.path) {
                                continuation.resume(returning: transcriptTxt)
                            } else {
                                self.logger.warning("Transcription completed but transcript file not found")
                                continuation.resume(returning: nil)
                            }
                        }
                    }
                } else {
                    // Log detailed error information
                    let errorLines = output.components(separatedBy: .newlines).filter { !$0.isEmpty }
                    let errorPreview = errorLines.prefix(10).joined(separator: "\n")
                    self.logger.error("Transcription failed with status \(process.terminationStatus)")
                    self.logger.error("Error output: \(errorPreview, privacy: .public)")
                    
                    // Print full error to console for debugging
                    print("=== Transcription Error ===")
                    print("Exit code: \(process.terminationStatus)")
                    print("Output:")
                    print(output)
                    print("===========================")
                    
                    continuation.resume(returning: nil)
                }
            }
            
            do {
                let cmd = "\(process.executableURL?.lastPathComponent ?? "python3") \(process.arguments?.joined(separator: " ") ?? "")"
                onLog("🚀 Running: \(cmd)")
                try process.run()
            } catch {
                let errorMsg = "❌ Failed to start: \(error.localizedDescription)"
                logger.error("Failed to start transcription process: \(error.localizedDescription)")
                onLog(errorMsg)
                continuation.resume(returning: nil)
            }
        }
    }
}










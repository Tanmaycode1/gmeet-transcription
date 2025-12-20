import Foundation
import AppKit
import OSLog
import Combine

/// Monitors Chrome and Safari for active Google Meet sessions
@MainActor
@Observable
final class GoogleMeetMonitor {
    
    private let logger = Logger(subsystem: kAppSubsystem, category: "GoogleMeetMonitor")
    
    private(set) var isMonitoring = false
    private(set) var meetActive = false
    private(set) var detectedBrowser: String?
    private(set) var detectedProcess: AudioProcess?
    private(set) var currentMeetingID: String?
    
    nonisolated(unsafe) private var pollingTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var lastCheckTime: TimeInterval = 0
    private let checkCooldown: TimeInterval = 0.5
    
    var onMeetDetected: ((AudioProcess, String) -> Void)? // Pass process and meeting ID
    var onMeetEnded: (() -> Void)?
    
    private let processController: AudioProcessController
    
    init(processController: AudioProcessController) {
        self.processController = processController
        setupWorkspaceObservers()
    }
    
    func startMonitoring() {
        guard !isMonitoring else { return }
        
        logger.info("Starting Google Meet monitoring")
        isMonitoring = true
        meetActive = false
        
        // Start polling immediately and then every 3 seconds
        pollingTask = Task { @MainActor in
            await checkMeetStatus()
            
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000) // 3 seconds
                if !Task.isCancelled {
                    await checkMeetStatus()
                }
            }
        }
    }
    
    func stopMonitoring() {
        guard isMonitoring else { return }
        
        logger.info("Stopping Google Meet monitoring")
        isMonitoring = false
        pollingTask?.cancel()
        pollingTask = nil
        
        if meetActive {
            meetActive = false
            onMeetEnded?()
        }
    }
    
    private func setupWorkspaceObservers() {
        let workspace = NSWorkspace.shared
        let nc = workspace.notificationCenter
        
        // Monitor app activation
        nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self, self.isMonitoring else { return }
            if self.isBrowserApp(notification) {
                Task { @MainActor in
                    await self.checkMeetStatus()
                }
            }
        }
        
        // Monitor app launch
        nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self, self.isMonitoring else { return }
            if self.isBrowserApp(notification) {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second delay
                    await self.checkMeetStatus()
                }
            }
        }
        
        // Monitor app termination
        nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self, self.isMonitoring else { return }
            if self.isBrowserApp(notification) {
                Task { @MainActor in
                    await self.checkMeetStatus()
                }
            }
        }
    }
    
    private func isBrowserApp(_ notification: Notification) -> Bool {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return false
        }
        let bundleID = app.bundleIdentifier
        return bundleID == "com.google.Chrome" || bundleID == "com.apple.Safari"
    }
    
    func checkMeetStatus() async {
        let currentTime = Date().timeIntervalSince1970
        guard currentTime - lastCheckTime >= checkCooldown else { return }
        lastCheckTime = currentTime
        
        do {
            let browsers = getRunningBrowsers()
            var foundActive = false
            var foundBrowser: String?
            var foundProcess: AudioProcess?
            var foundMeetingID: String?
            
            for browserName in browsers {
                if let meetingID = await getMeetIDFromBrowser(browserName) {
                    foundActive = true
                    foundBrowser = browserName
                    foundMeetingID = meetingID
                    
                    // Find the browser process in our process list
                    foundProcess = findBrowserProcess(browserName: browserName)
                    break
                }
            }
            
            // Handle state changes
            if foundActive != meetActive || foundMeetingID != currentMeetingID {
                let previousMeetingID = currentMeetingID
                meetActive = foundActive
                detectedBrowser = foundBrowser
                detectedProcess = foundProcess
                currentMeetingID = foundMeetingID
                
                if foundActive, let process = foundProcess, let meetingID = foundMeetingID {
                    logger.info("Google Meet detected in \(foundBrowser ?? "unknown") with ID: \(meetingID)")
                    onMeetDetected?(process, meetingID)
                } else {
                    logger.info("Google Meet ended (previous ID: \(previousMeetingID ?? "none"))")
                    currentMeetingID = nil
                    onMeetEnded?()
                }
            } else if foundActive, let process = foundProcess, detectedProcess?.id != process.id {
                // Same state but different process (e.g., browser restarted)
                detectedProcess = process
                logger.info("Browser process changed, updating")
            }
        } catch {
            logger.error("Error checking Meet status: \(error.localizedDescription)")
        }
    }
    
    private func getRunningBrowsers() -> [String] {
        let workspace = NSWorkspace.shared
        let runningApps = workspace.runningApplications
        var browsers: [String] = []
        
        for app in runningApps {
            let bundleID = app.bundleIdentifier
            if bundleID == "com.google.Chrome" || bundleID == "com.apple.Safari" {
                if let name = app.localizedName {
                    browsers.append(name)
                }
            }
        }
        
        return browsers
    }
    
    private func findBrowserProcess(browserName: String) -> AudioProcess? {
        // For Chrome, look for "Google Chrome Helper" processes (where audio is actually processed)
        // For Safari, use the main Safari process
        if browserName.contains("Chrome") {
            // Look for Chrome Helper processes, prefer ones with audio active
            var helperProcesses: [AudioProcess] = []
            
            for group in processController.processGroups {
                for process in group.processes {
                    // Check if it's a Chrome Helper process
                    if process.name.contains("Google Chrome Helper") || 
                       process.name.contains("Chrome Helper") {
                        helperProcesses.append(process)
                    }
                }
            }
            
            // Prefer processes with active audio
            if let activeHelper = helperProcesses.first(where: { $0.audioActive }) {
                return activeHelper
            }
            
            // Fall back to any helper process
            return helperProcesses.first
        } else {
            // Safari - use main Safari process
            let bundleID = "com.apple.Safari"
            for group in processController.processGroups {
                for process in group.processes {
                    if process.bundleID == bundleID {
                        return process
                    }
                }
            }
        }
        
        return nil
    }
    
    private func getMeetIDFromBrowser(_ browserName: String) async -> String? {
        let script: String
        if browserName.contains("Chrome") {
            script = """
            tell application "Google Chrome"
                set meetingID to ""
                repeat with w in windows
                    repeat with t in tabs of w
                        set tabURL to URL of t
                        if tabURL contains "meet.google.com/" then
                            set urlParts to my split(tabURL, "meet.google.com/")
                            if (count of urlParts) > 1 then
                                set afterMeet to item 2 of urlParts
                                set idPart to my split(afterMeet, "?")
                                set potentialID to item 1 of idPart
                                -- Check if it's a valid meeting ID (contains hyphens, typical format: abc-defg-hij)
                                if length of potentialID > 0 and potentialID is not equal to "" and potentialID contains "-" then
                                    set meetingID to potentialID
                                    exit repeat
                                end if
                            end if
                        end if
                    end repeat
                    if meetingID is not equal to "" then exit repeat
                end repeat
                return meetingID
            end tell
            
            on split(theString, theDelimiter)
                set oldDelimiters to AppleScript's text item delimiters
                set AppleScript's text item delimiters to theDelimiter
                set theArray to every text item of theString
                set AppleScript's text item delimiters to oldDelimiters
                return theArray
            end split
            """
        } else {
            // Safari
            script = """
            tell application "Safari"
                set meetingID to ""
                repeat with w in windows
                    repeat with t in tabs of w
                        set tabURL to URL of t
                        if tabURL contains "meet.google.com/" then
                            set urlParts to my split(tabURL, "meet.google.com/")
                            if (count of urlParts) > 1 then
                                set afterMeet to item 2 of urlParts
                                set idPart to my split(afterMeet, "?")
                                set potentialID to item 1 of idPart
                                -- Check if it's a valid meeting ID (contains hyphens, typical format: abc-defg-hij)
                                if length of potentialID > 0 and potentialID is not equal to "" and potentialID contains "-" then
                                    set meetingID to potentialID
                                    exit repeat
                                end if
                            end if
                        end if
                    end repeat
                    if meetingID is not equal to "" then exit repeat
                end repeat
                return meetingID
            end tell
            
            on split(theString, theDelimiter)
                set oldDelimiters to AppleScript's text item delimiters
                set AppleScript's text item delimiters to theDelimiter
                set theArray to every text item of theString
                set AppleScript's text item delimiters to oldDelimiters
                return theArray
            end split
            """
        }
        
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            
            do {
                try process.run()
                process.waitUntilExit()
                
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                // Return the meeting ID if it's not empty, otherwise nil
                let result = output.isEmpty ? nil : output
                continuation.resume(returning: result)
            } catch {
                logger.error("Failed to run AppleScript: \(error.localizedDescription)")
                continuation.resume(returning: nil)
            }
        }
    }
    
    deinit {
        // Cancel polling task (nonisolated access is safe here)
        pollingTask?.cancel()
    }
}


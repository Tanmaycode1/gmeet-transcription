import SwiftUI

@MainActor
struct RootView: View {
    @State private var permission = AudioRecordingPermission()

    var body: some View {
        Group {
            switch permission.status {
            case .unknown:
                requestPermissionView
            case .authorized:
                recordingView
            case .denied:
                permissionDeniedView
            }
        }
    }

    @ViewBuilder
    private var requestPermissionView: some View {
        Form {
            Section {
                LabeledContent("Please Allow Audio Recording") {
                    Button("Allow") {
                        permission.request()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var permissionDeniedView: some View {
        Form {
            Section {
                LabeledContent("Audio Recording Permission Required") {
                    Button("Open System Settings") {
                        NSWorkspace.shared.openSystemSettings()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var recordingView: some View {
        TabView {
            ProcessSelectionView()
                .tabItem {
                    Label("Recording", systemImage: "mic.fill")
                }
            
            MeetListView()
                .tabItem {
                    Label("Recordings", systemImage: "folder.fill")
                }
            
            LogsView()
                .tabItem {
                    Label("Logs", systemImage: "doc.text")
                }
        }
    }
}

extension NSWorkspace {
    func openSystemSettings() {
        guard let url = urlForApplication(withBundleIdentifier: "com.apple.systempreferences") else {
            assertionFailure("Failed to get System Settings app URL")
            return
        }

        openApplication(at: url, configuration: .init())
    }
}

#if DEBUG
#Preview {
    RootView()
}
#endif

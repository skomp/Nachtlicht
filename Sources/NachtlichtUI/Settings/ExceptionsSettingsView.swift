import AppKit
import NachtlichtCore
import NachtlichtPlatform
import SwiftUI

struct ExceptionsSettingsView: View {
    let model: AppModel
    /// Running apps, read when the tab appears and when an app launches or quits; never at test time.
    @State private var running: [AppException] = []

    private var workspace: NotificationCenter { NSWorkspace.shared.notificationCenter }

    private var exceptions: [AppException] { model.state.config.exceptions }

    var body: some View {
        Form {
            Section {
                if exceptions.isEmpty {
                    Text("No exceptions")
                        .foregroundStyle(.secondary)
                }
                ForEach(exceptions, id: \.bundleID) { x in
                    HStack {
                        Text(x.name)
                        Spacer()
                        Button("−") { model.send(.removeException(bundleID: x.bundleID)) }
                            .accessibilityLabel("Remove \(x.name)")
                    }
                }
            }

            Section {
                let candidates = running.filter { app in !exceptions.contains { $0.bundleID == app.bundleID } }
                Menu("Add") {
                    if candidates.isEmpty {
                        Text("No other apps are running")
                    }
                    ForEach(candidates, id: \.bundleID) { app in
                        Button(app.name) { model.send(.addException(app)) }
                    }
                }
                .accessibilityLabel("Add an exception")

                Text(
                    "Nachtlicht pauses while one of these apps is in front and resumes the current profile when you switch away."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { running = runningApps() }
        .onReceive(workspace.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            running = runningApps()
        }
        .onReceive(workspace.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            running = runningApps()
        }
    }
}

import AppKit
import SwiftUI
import TFTHelperCore

@main
@MainActor
struct TFTHelperApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        Window("TFT Helper", id: "helper") {
            MainWindowView()
                .environmentObject(appState)
        }
        .defaultSize(width: 340, height: 760)
        .windowResizability(.contentSize)

        MenuBarExtra {
            MenuBarMenuView()
                .environmentObject(appState)
        } label: {
            Text(appState.menuBarTitle)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuBarMenuView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Drop Stamp (⌘⇧M)") {
            appState.dropStamp()
        }
        .disabled(!appState.isRecording)

        Divider()

        Button("Open Helper Window") {
            openWindow(id: "helper")
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()

        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
    }
}

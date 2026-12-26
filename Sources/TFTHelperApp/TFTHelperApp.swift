import AppKit
import SwiftUI

@main
struct TFTHelperApp: App {
    static let windowID = "helper"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("TFT Helper", id: Self.windowID) {
            RootView(model: delegate.model, builder: delegate.builder)
                .frame(minWidth: 380, maxWidth: .infinity, minHeight: 620, maxHeight: .infinity)
        }
        .defaultSize(width: 420, height: 900)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                SettingsCommand(model: delegate.model)
            }
            CommandGroup(after: .appInfo) {
                UpdateCommand(updater: delegate.updater)
            }
        }

        MenuBarExtra {
            MenuBarMenu(model: delegate.model, updater: delegate.updater)
        } label: {
            MenuBarLabel(model: delegate.model)
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Owns the app's state, so it outlives the window, and finishes the video
/// file before the app quits.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) lazy var model = AppModel(controller: RecordingController())
    private(set) lazy var builder = BuilderStore()
    private(set) lazy var updater = AppUpdater()

    private var isFinishing = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.controller.phase != .idle else { return .terminateNow }
        guard !isFinishing else { return .terminateLater }
        isFinishing = true
        Task {
            await model.controller.stopForQuit()
            finishQuitting()
        }
        // Never keep a logout or shutdown waiting forever.
        let timeout = Timer(timeInterval: 20, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishQuitting() }
        }
        RunLoop.main.add(timeout, forMode: .common)
        return .terminateLater
    }

    private func finishQuitting() {
        guard isFinishing else { return }
        isFinishing = false
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}

// MARK: - Menus

private struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        Text(model.menuBarTitle)
    }
}

/// Reads no clock, so an open menu is not rebuilt every second.
private struct MenuBarMenu: View {
    let model: AppModel
    let updater: AppUpdater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(recordTitle) { model.controller.toggleRecording() }
            .disabled(model.phase == .stopping)
        Button("加標記（⌘⇧M）") { model.controller.dropStamp() }
            .disabled(!model.isRecording)
        Divider()
        Button("打開 TFT Helper") {
            openWindow(id: TFTHelperApp.windowID)
            NSApp.activate(ignoringOtherApps: true)
        }
        UpdateCommand(updater: updater)
        Divider()
        Button("結束 TFT Helper") {
            // From the run loop rather than inside this action: while the app
            // waits for the video to be finalized, the main queue must be free.
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
        }
    }

    private var recordTitle: String {
        switch model.phase {
        case .idle: return "開始錄影"
        case .waitingForWindow: return "停止等待遊戲視窗"
        case .recording: return "停止錄影"
        case .stopping: return "正在儲存錄影…"
        }
    }
}

private struct UpdateCommand: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        Button("檢查更新…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }
}

private struct SettingsCommand: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("設定…") {
            openWindow(id: TFTHelperApp.windowID)
            model.isShowingSettings = true
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}

import SwiftUI
import TFTHelperCore

enum MainTab: String, CaseIterable, Identifiable, Hashable {
    case recordings = "Recordings"
    case compItems = "Comp & Items"
    case flex = "Flex"

    var id: String { rawValue }
}

struct MainWindowView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: MainTab = .recordings
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            statusBar
            Divider()
            Picker("Tab", selection: $selectedTab) {
                ForEach(MainTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            Divider()

            Group {
                switch selectedTab {
                case .recordings:
                    RecordingsView(showSettings: $showSettings)
                case .compItems:
                    CompItemsView()
                case .flex:
                    FlexBuilderView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 340, height: 760)
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(appState)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(appState.isRecording ? Color.red : Color.secondary)
                .frame(width: 8, height: 8)
            Text(recordingLabel)
                .font(.system(.headline, design: .monospaced))
            if appState.isRecording {
                Text(formattedElapsed)
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                appState.dropStamp()
            } label: {
                Label("+ Stamp", systemImage: "bookmark.fill")
            }
            .controlSize(.small)
            .disabled(!appState.isRecording)
            .help("Drop a timestamped stamp (⌘⇧M)")

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var recordingLabel: String {
        appState.isRecording ? "REC" : "Idle"
    }

    private var formattedElapsed: String {
        let total = max(0, Int(appState.elapsedSeconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

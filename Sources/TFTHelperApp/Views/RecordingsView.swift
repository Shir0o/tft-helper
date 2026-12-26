import AppKit
import Foundation
import SwiftUI
import TFTHelperCore

struct RecordingsView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var showSettings: Bool

    var body: some View {
        VStack(spacing: 0) {
            if appState.recordings.isEmpty {
                ContentUnavailableView(
                    "No Recordings Yet",
                    systemImage: "video",
                    description: Text("Start a TFT game in windowed mode. The helper auto-records locally and keeps a rolling 20-game library.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(appState.recordings) { sidecar in
                            RecordingRow(sidecar: sidecar)
                        }
                    }
                    .padding(8)
                }
            }

            Divider()
            footer
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text("\(diskUsageText) / \(appState.recordings.count) games")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                statusDot(label: "LCU", ok: appState.lcuConnected)
                statusDot(label: "API Key", ok: appState.hasRiotAPIKey)
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Settings")
            }
            if !appState.statusMessage.isEmpty {
                Text(appState.statusMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func statusDot(label: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(ok ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 6, height: 6)
            Text("\(label) \(ok ? "●" : "○")")
                .font(.caption2)
                .foregroundStyle(ok ? .primary : .secondary)
        }
    }

    private var diskUsageText: String {
        let directory = appState.sidecarStore?.directoryURL ?? SidecarStore.defaultDirectoryURL()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        var total: Int64 = 0
        for url in urls {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

private struct RecordingRow: View {
    @EnvironmentObject private var appState: AppState
    let sidecar: Sidecar

    private var paths: (videoURL: URL, sidecarURL: URL) {
        if let store = appState.sidecarStore {
            return store.pathPair(forMatchID: sidecar.matchId)
        }
        let directory = SidecarStore.defaultDirectoryURL()
        return (
            directory.appendingPathComponent("\(sidecar.matchId).mp4"),
            directory.appendingPathComponent("\(sidecar.matchId).json")
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                placementBadge
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set19 · \(durationText) · \(sidecar.stamps.count) \(sidecar.stamps.count == 1 ? "stamp" : "stamps")")
                        .font(.subheadline)
                    Text(sidecar.matchId)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button {
                    appState.toggleStar(sidecar)
                } label: {
                    Image(systemName: sidecar.starred ? "star.fill" : "star")
                        .foregroundStyle(sidecar.starred ? Color.yellow : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(sidecar.starred ? "Preserved from auto-delete" : "Star to preserve")
            }

            HStack(spacing: 6) {
                Button("Copy Path") {
                    copyPaths()
                }
                .controlSize(.mini)
                Button("Reveal in Finder") {
                    revealInFinder()
                }
                .controlSize(.mini)
                Spacer()
                Button {
                    appState.deleteRecording(sidecar)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .controlSize(.mini)
                .help("Delete recording")
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private var placementBadge: some View {
        let placement = sidecar.placement
        let color: Color = {
            guard let placement else { return Color.secondary }
            if placement == 1 { return Color.orange }
            if placement <= 4 { return Color.green }
            return Color.red
        }()
        return Text(placement.map { "#\($0)" } ?? "—")
            .font(.caption.bold())
            .foregroundStyle(color)
            .frame(minWidth: 28)
            .padding(.vertical, 3)
            .padding(.horizontal, 4)
            .background(color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var durationText: String {
        let seconds = Int(sidecar.durationSeconds)
        if seconds >= 60 {
            return "\(seconds / 60)m"
        }
        return "\(seconds)s"
    }

    private func copyPaths() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("\(paths.videoURL.path)\n\(paths.sidecarURL.path)", forType: .string)
    }

    private func revealInFinder() {
        let urls = [paths.videoURL, paths.sidecarURL].filter { FileManager.default.fileExists(atPath: $0.path) }
        if urls.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting([paths.sidecarURL])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("riotAPIKey") private var apiKey: String = ""
    @AppStorage("retentionLimit") private var retentionLimit: Int = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings")
                .font(.title3.bold())

            VStack(alignment: .leading, spacing: 4) {
                Text("Riot Personal API Key")
                    .font(.headline)
                SecureField("RGAPI-…", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                Text("Stored locally in UserDefaults. Used only for post-game TFT-MATCH-V1 enrichment; never for live overlays.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Stepper("Keep last \(retentionLimit) games", value: $retentionLimit, in: 1...200)
                Text("Rolling \(retentionLimit)-game cap. Starred recordings are never auto-deleted.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                Text("Global stamp hotkey: ⌘⇧M")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    appState.updateRetentionLimit(retentionLimit)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 310)
    }
}

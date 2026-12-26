import SwiftUI
import TFTHelperCore

/// The library of recorded games.
struct RecordingsView: View {
    let model: AppModel
    let wide: Bool

    @State private var pendingDelete: Sidecar?
    @State private var isConfirmingDelete = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: 12) {
                    if model.needsScreenPermission {
                        PermissionNotice(model: model)
                    }
                    if model.recordings.isEmpty {
                        RecordingsEmpty(autoRecord: model.autoRecord)
                    } else {
                        list
                    }
                }
                .padding(wide ? 20 : 12)
            }
            RecordingsFooter(model: model)
        }
        .confirmationDialog(
            "刪除這場錄影？",
            isPresented: $isConfirmingDelete,
            presenting: pendingDelete
        ) { sidecar in
            Button("刪除", role: .destructive) { model.controller.delete(sidecar) }
            Button("取消", role: .cancel) {}
        } message: { sidecar in
            Text("\(RecordingRow.dateText(sidecar)) 的影片和標記會永久刪除，無法復原。")
        }
    }

    private var list: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 340), spacing: 12, alignment: .top)],
            spacing: 10
        ) {
            ForEach(model.recordings) { sidecar in
                RecordingRow(sidecar: sidecar, controller: model.controller, results: model.results) {
                    pendingDelete = sidecar
                    isConfirmingDelete = true
                }
            }
        }
    }
}

private struct PermissionNotice: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        NoticeView(
            symbol: "lock.shield.fill",
            title: "需要「螢幕錄製」權限",
            message: "在「系統設定」>「隱私權與安全性」中允許 TFT Helper，然後重新打開 App。只會錄遊戲視窗。",
            tint: palette.gold,
            actionTitle: "打開系統設定",
            action: { model.controller.openScreenRecordingSettings() }
        )
    }
}

private struct RecordingsEmpty: View {
    let autoRecord: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 40))
                .foregroundStyle(palette.secondary)
                .accessibilityHidden(true)
            Text("還沒有錄影")
                .ui(18, .bold)
                .foregroundStyle(palette.text)
            Text(explanation)
                .ui(14)
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private var explanation: String {
        let stamps = "錄影時按 ⌘⇧M 可以加標記。影片只存在這台 Mac 上。"
        return autoRecord
            ? "對戰開始時會自動錄下遊戲視窗，結束後自動停止。也可以按上方的「開始錄影」。\n\(stamps)"
            : "自動錄影已關閉。按上方的「開始錄影」手動錄影，或到設定重新開啟自動錄影。\n\(stamps)"
    }
}

private struct RecordingsFooter: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Label(usage, systemImage: "internaldrive")
            Spacer(minLength: 0)
            Text("最多保留 \(model.retentionLimit) 場")
        }
        .ui(12, .medium, digits: true)
        .lineLimit(1)
        .foregroundStyle(palette.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.sidebar)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.divider).frame(height: 1)
        }
    }

    private var usage: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        let size = formatter.string(fromByteCount: model.diskUsageBytes)
        return "\(model.recordings.count) 場錄影，共 \(size)"
    }
}

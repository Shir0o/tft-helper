import SwiftUI

/// Edits a draft; nothing changes, and nothing is deleted, until 完成.
struct SettingsView: View {
    let model: AppModel
    @State private var autoRecord: Bool
    @State private var limit: Int
    @State private var isConfirming = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private static let disclaimer = """
    TFT Helper isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games \
    or anyone officially involved in producing or managing Riot Games properties. Riot Games and all \
    associated properties are trademarks or registered trademarks of Riot Games, Inc.
    """

    init(model: AppModel) {
        self.model = model
        _autoRecord = State(initialValue: model.autoRecord)
        _limit = State(initialValue: model.retentionLimit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("設定")
                .ui(18, .bold)
                .accessibilityAddTraits(.isHeader)
            recordingSection
            Divider()
            hotkeySection
            Divider()
            aboutSection
            buttons
        }
        .foregroundStyle(palette.text)
        .padding(20)
        .frame(width: 350)
        .background(palette.page)
        .confirmationDialog(
            "要刪除 \(deletions) 部舊錄影嗎？",
            isPresented: $isConfirming
        ) {
            Button("刪除並套用", role: .destructive, action: apply)
            Button("取消", role: .cancel) {}
        } message: {
            Text("最多保留 \(limit) 場時，最舊的 \(deletions) 部會永久刪除，無法復原。加星號的不會刪除。")
        }
    }

    private var deletions: Int {
        limit == model.retentionLimit ? 0 : model.deletions(ifLimitedTo: limit)
    }

    private var recordingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $autoRecord) {
                Text("開始對戰時自動錄影").ui(14, .medium)
            }
            .toggleStyle(.switch)
            Stepper(value: $limit, in: 1...200) {
                Text("最多保留 \(limit) 場").ui(14, .medium, digits: true)
            }
            note("超過時會刪除最舊的錄影。加星號的錄影永遠不會自動刪除。")
        }
    }

    private var hotkeySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("全域快捷鍵 ⌘⇧M").ui(14, .medium)
            note("錄影時在遊戲中按下，就會在目前的時間加標記。")
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TFT Helper 不會連接《英雄聯盟》用戶端或任何 Riot 服務。錄影只存在這台 Mac 上。")
                .ui(13, .medium)
                .fixedSize(horizontal: false, vertical: true)
            note(Self.disclaimer)
                .environment(\.locale, Locale(identifier: "en_US"))
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer()
            Button {
                dismiss()
            } label: {
                Text("取消").ui(14, .medium)
            }
            .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.text, outline: palette.outline))
            .keyboardShortcut(.cancelAction)
            Button {
                if deletions > 0 { isConfirming = true } else { apply() }
            } label: {
                Text("完成").ui(14, .bold)
            }
            .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent))
            .keyboardShortcut(.defaultAction)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .ui(12)
            .foregroundStyle(palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func apply() {
        model.applySettings(autoRecord: autoRecord, retentionLimit: limit)
        dismiss()
    }
}

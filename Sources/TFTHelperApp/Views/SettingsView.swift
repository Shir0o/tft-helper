import SwiftUI
import TFTHelperCore

/// Edits a draft; nothing changes, and nothing is deleted, until 完成.
struct SettingsView: View {
    let model: AppModel
    @State private var autoRecord: Bool
    @State private var limit: Int
    @State private var results: MatchResults.Draft
    @State private var hasSavedKey = false
    @State private var problem: String?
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
        _results = State(initialValue: model.results.draft)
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
            resultsSection
            Divider()
            aboutSection
            if let problem {
                Text(problem)
                    .ui(13, .medium)
                    .foregroundStyle(palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .foregroundStyle(palette.text)
        .padding(20)
        .frame(width: 350)
        .background(palette.page)
        .onAppear { hasSavedKey = RiotKeychain.hasKey() }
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
            note("會查看 TFT 在這台 Mac 上的記錄檔，得知對戰何時開始和結束。不會保存或傳送其中的內容。")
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

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $results.isEnabled) {
                Text("對戰結束後取得戰績").ui(14, .medium)
            }
            .toggleStyle(.switch)
            if results.isEnabled {
                HStack(spacing: 8) {
                    field("Riot ID") {
                        TextField("Riot ID", text: $results.riotID, prompt: prompt("名稱#標籤"))
                            .textFieldStyle(.plain)
                    }
                    regionMenu.frame(width: 120)
                }
                field("API 金鑰") {
                    SecureField("API 金鑰", text: $results.newKey, prompt: prompt(keyPrompt))
                        .textFieldStyle(.plain)
                }
            }
            if hasSavedKey { savedKeyRow }
            note("""
            為錄影加上名次、最終陣容和羈絆。遊戲結束且沒有錄影時，才會用你的 Riot ID 和金鑰查詢 Riot 官方 API，\
            只保存你自己的結果。個人金鑰可在 Riot Developer Portal 申請，會存在這台 Mac 的鑰匙圈。開發用金鑰每 24 小時會過期。
            """)
        }
    }

    private var keyPrompt: String {
        hasSavedKey && !results.removesKey ? "已儲存，輸入可更換" : "貼上個人金鑰"
    }

    private var savedKeyRow: some View {
        HStack(spacing: 8) {
            Text(results.removesKey ? "按「完成」後會移除金鑰" : "金鑰已存在鑰匙圈")
                .ui(13)
                .foregroundStyle(palette.secondary)
            Spacer(minLength: 0)
            Button {
                results.removesKey.toggle()
            } label: {
                Text(results.removesKey ? "復原" : "移除金鑰").ui(13, .medium)
            }
            .buttonStyle(FilledButtonStyle(
                fill: .clear,
                foreground: results.removesKey ? palette.text : palette.error,
                outline: palette.outline,
                height: 28
            ))
        }
    }

    private var regionMenu: some View {
        Menu {
            Picker("地區", selection: $results.region) {
                ForEach(RiotRegion.allCases) { region in
                    Text(region.name).tag(region)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            SelectLabel(title: results.region.name)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text))
        .accessibilityLabel("地區")
        .accessibilityValue(results.region.name)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        content()
            .ui(14)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(palette.control, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(label)
    }

    private func prompt(_ text: String) -> Text {
        Text(text).foregroundStyle(palette.secondary)
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TFT Helper 不會連接《英雄聯盟》用戶端。除非開啟「對戰結束後取得戰績」，否則也不會連接任何 Riot 服務；遊戲進行中一律不會。錄影只存在這台 Mac 上。")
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
        problem = model.results.apply(results)
        guard problem == nil else { return }
        model.applySettings(autoRecord: autoRecord, retentionLimit: limit)
        dismiss()
    }
}

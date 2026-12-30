import AppKit
import SwiftUI

/// How to let Claude on this Mac save comps here.
struct ConnectClaudeView: View {
    @State private var problem: String?
    @State private var showsCopied = false
    @State private var isAdding = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("用 Claude 新增陣容")
                .ui(18, .bold)
                .accessibilityAddTraits(.isHeader)
            section("連接一次就好") {
                note("Claude App：按下面的按鈕，再到 Claude 裡按「安裝」（Install）。")
                Button(action: addToApp) {
                    Text("加到 Claude").ui(14, .bold)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent))
                .disabled(isAdding)
                note("終端機裡的 Claude Code：貼上這行指令。")
                Button(action: copyCommand) {
                    Text(showsCopied ? "已拷貝" : "拷貝指令").ui(13, .medium)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text, height: 32))
                .help(ClaudeConnection.terminalCommand)
            }
            Divider()
            section("之後每次") {
                note("把陣容截圖貼給 Claude，說「存到 TFT Helper」。Claude 看不清楚的地方會標出來，讓你確認。")
            }
            if let problem {
                Text(problem)
                    .ui(13, .medium)
                    .foregroundStyle(palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("完成").ui(14, .bold)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text))
                .keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(palette.text)
        .padding(20)
        .frame(width: 350)
        .background(palette.page)
        .onExitCommand { dismiss() }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).ui(14, .bold)
            content()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .ui(13)
            .foregroundStyle(palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func addToApp() {
        problem = nil
        isAdding = true
        Task {
            do {
                try await ClaudeConnection.addToClaudeApp()
            } catch {
                problem = error.localizedDescription
            }
            isAdding = false
        }
    }

    private func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ClaudeConnection.terminalCommand, forType: .string)
        showsCopied = true
    }
}

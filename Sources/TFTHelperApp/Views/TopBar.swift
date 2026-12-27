import SwiftUI

/// Recording state and controls, shown above the recordings.
struct TopBar: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            RecordingStatus(model: model)
            Spacer(minLength: 0)
            RecordButton(model: model)
            settingsButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.sidebar)
    }

    private var settingsButton: some View {
        Button {
            model.isShowingSettings = true
        } label: {
            Image(systemName: "gearshape.fill").ui(15)
        }
        .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.text, height: 36, horizontalPadding: 6))
        .accessibilityLabel("設定")
        .help("設定（⌘,）")
    }
}

private struct RecordingStatus: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .ui(16, .bold)
                .foregroundStyle(iconColor)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .ui(13, .bold)
                    .foregroundStyle(palette.text)
                if model.isRecording {
                    ElapsedClock(model: model)
                } else if let detail {
                    Text(detail)
                        .ui(12)
                        .foregroundStyle(palette.secondary)
                }
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch model.phase {
        case .idle: return "未錄影"
        case .waitingForWindow: return "等待遊戲視窗"
        case .recording: return "錄影中"
        case .stopping: return "正在儲存"
        }
    }

    private var detail: String? {
        switch model.phase {
        case .idle:
            if model.gameRunning { return "遊戲執行中" }
            return model.autoRecord ? "開始對戰後自動錄影" : "自動錄影已關閉"
        case .waitingForWindow: return "找到後就開始錄"
        case .recording: return nil
        case .stopping: return "請稍候"
        }
    }

    private var symbol: String {
        switch model.phase {
        case .idle: return "circle"
        case .waitingForWindow: return "hourglass"
        case .recording: return "record.circle.fill"
        case .stopping: return "square.and.arrow.down"
        }
    }

    private var iconColor: Color {
        model.isRecording ? palette.error : palette.secondary
    }
}

/// The only view in the window that redraws every second.
private struct ElapsedClock: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        Text(Formatting.clock(model.elapsedSeconds))
            .ui(15, .bold, digits: true)
            .foregroundStyle(palette.text)
            .accessibilityLabel(Formatting.spokenDuration(model.elapsedSeconds))
    }
}

private struct RecordButton: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            model.controller.toggleRecording()
        } label: {
            Label(title, systemImage: symbol).ui(14, .bold)
        }
        .buttonStyle(FilledButtonStyle(fill: fill, foreground: foreground, horizontalPadding: 10))
        .fixedSize()
        .disabled(model.phase == .stopping)
        .help(title)
    }

    private var title: String {
        switch model.phase {
        case .idle: return "開始錄影"
        case .waitingForWindow: return "停止等待"
        case .recording, .stopping: return "停止錄影"
        }
    }

    private var symbol: String {
        model.phase == .idle ? "record.circle" : "stop.fill"
    }

    private var fill: Color {
        model.phase == .idle ? Palette.record : palette.selection
    }

    private var foreground: Color {
        model.phase == .idle ? .white : palette.page
    }
}

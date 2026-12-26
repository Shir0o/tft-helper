import SwiftUI
import TFTHelperCore

struct RecordingRow: View {
    let sidecar: Sidecar
    let controller: RecordingController
    let results: MatchResults
    let requestDelete: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PlacementMenu(placement: sidecar.placement) { placement in
                    controller.setPlacement(placement, for: sidecar)
                }
                details
                Spacer(minLength: 0)
                starButton
            }
            MatchResultSection(sidecar: sidecar, results: results)
            RecordingActions(
                sidecar: sidecar,
                hasVideo: controller.videoURL(for: sidecar) != nil,
                controller: controller,
                requestDelete: requestDelete
            )
        }
        .padding(12)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(Self.dateText(sidecar)) 的錄影")
    }

    static func dateText(_ sidecar: Sidecar) -> String {
        sidecar.startedAt.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Formatting.locale)
        )
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Self.dateText(sidecar))
                .ui(14, .bold)
                .foregroundStyle(palette.text)
            Text("\(Formatting.duration(sidecar.durationSeconds))，\(sidecar.stamps.count) 個標記")
                .ui(13)
                .foregroundStyle(palette.secondary)
                .help(stampTimes)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private var stampTimes: String {
        guard !sidecar.stamps.isEmpty else { return "沒有標記" }
        let times = sidecar.stamps.map { Formatting.clock(Int($0.timestampSeconds)) }
        return "標記：" + times.joined(separator: "、")
    }

    private var starButton: some View {
        Button {
            controller.toggleStar(sidecar)
        } label: {
            Image(systemName: sidecar.starred ? "star.fill" : "star").ui(16, .bold)
        }
        .buttonStyle(FilledButtonStyle(
            fill: .clear,
            foreground: sidecar.starred ? palette.gold : palette.secondary,
            height: 32,
            horizontalPadding: 7
        ))
        .accessibilityLabel("保留")
        .accessibilityValue(sidecar.starred ? "已加星號" : "未加星號")
        .help(sidecar.starred ? "已保留，不會自動刪除" : "加星號保留，不自動刪除")
    }
}

/// Badge that is also the menu for setting the placement by hand.
private struct PlacementMenu: View {
    let placement: Int?
    let set: (Int?) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Menu {
            Picker("名次", selection: Binding(get: { placement }, set: { set($0) })) {
                ForEach(1...8, id: \.self) { place in
                    Text(Formatting.placement(place)).tag(Int?.some(place))
                }
                Text("未設定").tag(Int?.none)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(placement == nil ? "名次" : Formatting.placement(placement)).ui(14, .bold)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(
            fill: fill,
            foreground: placement == nil ? palette.secondary : .ink,
            outline: placement == nil ? palette.outline : nil,
            height: 40,
            horizontalPadding: 0,
            expands: true
        ))
        .frame(width: 64)
        .accessibilityLabel("名次")
        .accessibilityValue(Formatting.placement(placement))
        .help("設定這場的名次")
    }

    /// First place is gold, the rest of the top four is silver.
    private var fill: Color {
        guard let placement else { return .clear }
        if placement == 1 { return palette.tierGold }
        return placement <= 4 ? palette.tierSilver : palette.tierUnique
    }
}

private struct RecordingActions: View {
    let sidecar: Sidecar
    let hasVideo: Bool
    let controller: RecordingController
    let requestDelete: () -> Void

    @State private var copies = 0
    @State private var showsCopied = false
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            Button {
                controller.openVideo(sidecar)
            } label: {
                Label("播放", systemImage: "play.fill").ui(13, .bold)
            }
            .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent, height: 32, horizontalPadding: 10))
            .disabled(!hasVideo)
            .help(hasVideo ? "播放錄影" : "找不到影片檔")

            secondary("在 Finder 顯示", help: "在 Finder 顯示檔案") {
                controller.revealInFinder(sidecar)
            }
            secondary(showsCopied ? "已拷貝" : "拷貝路徑", help: "拷貝影片和標記檔的路徑") {
                controller.copyPaths(sidecar)
                showsCopied = true
                copies += 1
            }
            Spacer(minLength: 0)
            deleteButton
        }
        .task(id: copies) {
            guard copies > 0 else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { showsCopied = false }
        }
    }

    private func secondary(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).ui(13, .medium)
        }
        .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text, height: 32, horizontalPadding: 9))
        .fixedSize()
        .help(help)
    }

    private var deleteButton: some View {
        Button(action: requestDelete) {
            Image(systemName: "trash").ui(14, .medium)
        }
        .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.error, height: 32, horizontalPadding: 7))
        .accessibilityLabel("刪除")
        .help("刪除這場錄影")
    }
}

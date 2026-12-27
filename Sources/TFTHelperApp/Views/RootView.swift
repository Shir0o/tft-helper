import SwiftUI

/// Picks the layout and palette from the window width and the system appearance.
struct RootView: View {
    static let wideWidth: CGFloat = 820

    let model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        @Bindable var model = model
        GeometryReader { proxy in
            let wide = proxy.size.width >= Self.wideWidth
            RootContent(model: model, wide: wide)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .environment(\.palette, Palette.make(dark: colorScheme == .dark, wide: wide))
        }
        .environment(\.locale, Formatting.locale)
        .sheet(isPresented: $model.isShowingSettings) {
            SettingsView(model: model)
                .environment(\.palette, Palette.make(dark: colorScheme == .dark, wide: false))
                .environment(\.locale, Formatting.locale)
        }
    }
}

private struct RootContent: View {
    let model: AppModel
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            TopBar(model: model)
            Rectangle().fill(palette.divider).frame(height: 1)
            ErrorNotice(model: model)
            RecordingsView(model: model, wide: wide)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.page)
        .foregroundStyle(palette.text)
    }
}

private struct ErrorNotice: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        if let message = visibleMessage {
            NoticeView(
                symbol: "exclamationmark.triangle.fill",
                title: message,
                tint: palette.error,
                actionTitle: message == RecordingController.permissionMessage ? "打開系統設定" : nil,
                action: { model.controller.openScreenRecordingSettings() },
                dismiss: { model.dismissError() }
            )
            .padding(.horizontal, 12)
            .padding(.top, 12)
        }
    }

    /// The recordings already have their own permission notice.
    private var visibleMessage: String? {
        if model.errorMessage == RecordingController.permissionMessage, model.needsScreenPermission {
            return nil
        }
        return model.errorMessage
    }
}

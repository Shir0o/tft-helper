import SwiftUI

/// Picks the layout and palette from the window width and the system appearance.
struct RootView: View {
    static let wideWidth: CGFloat = 820

    let model: AppModel
    let builder: BuilderStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        @Bindable var model = model
        GeometryReader { proxy in
            let wide = proxy.size.width >= Self.wideWidth
            RootContent(model: model, builder: builder, wide: wide)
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
    let builder: BuilderStore
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            TopBar(model: model)
            TabStrip(model: model)
            Rectangle().fill(palette.divider).frame(height: 1)
            ErrorNotice(model: model)
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.page)
        .foregroundStyle(palette.text)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch model.selectedTab {
        case .recordings:
            RecordingsView(model: model, wide: wide)
        case .builder:
            BuilderView(store: builder, wide: wide)
        }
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

    /// The recordings tab already has its own permission notice.
    private var visibleMessage: String? {
        if model.errorMessage == RecordingController.permissionMessage,
           model.needsScreenPermission, model.selectedTab == .recordings {
            return nil
        }
        return model.errorMessage
    }
}

private struct TabStrip: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MainTab.allCases) { tab in
                button(for: tab)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .background(palette.sidebar)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("分頁")
    }

    private func button(for tab: MainTab) -> some View {
        let isSelected = model.selectedTab == tab
        return Button {
            model.selectedTab = tab
        } label: {
            Label(tab.title, systemImage: tab.symbol).ui(14, .bold)
        }
        .buttonStyle(FilledButtonStyle(
            fill: isSelected ? palette.selection : palette.chip,
            foreground: isSelected ? palette.page : palette.text,
            height: 32,
            expands: true
        ))
        .keyboardShortcut(tab == .recordings ? "1" : "2", modifiers: .command)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

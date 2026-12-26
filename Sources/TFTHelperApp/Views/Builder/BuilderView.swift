import SwiftUI

/// The trait builder, in the wide or the narrow arrangement.
///
/// The champion pool scrolls by itself so the team stays in view. When the
/// window is too short for that, the whole page scrolls instead.
struct BuilderView: View {
    let store: BuilderStore
    let wide: Bool

    var body: some View {
        if store.data == nil {
            BuilderLoadError(store: store)
        } else if wide {
            WideBuilder(store: store)
        } else {
            NarrowBuilder(store: store)
        }
    }
}

private struct NarrowBuilder: View {
    let store: BuilderStore

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 10) {
                cards
                PoolPanel(store: store, wide: false, scrolls: true)
                    .frame(minHeight: 280, idealHeight: 280, maxHeight: .infinity)
            }
            .padding(12)

            ScrollView(.vertical) {
                VStack(spacing: 10) {
                    cards
                    PoolPanel(store: store, wide: false, scrolls: false)
                }
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private var cards: some View {
        TeamPanel(store: store, wide: false)
        CollabPanel(store: store, wide: false)
    }
}

private struct WideBuilder: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    private static let sidebarWidth: CGFloat = 232

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) {
                top
                line
                PoolPanel(store: store, wide: true, scrolls: true)
                    .frame(minHeight: 260, idealHeight: 260, maxHeight: .infinity)
            }

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    top
                    line
                    PoolPanel(store: store, wide: true, scrolls: false)
                }
            }
        }
    }

    /// The team sets the height; the trait list scrolls inside it.
    private var top: some View {
        VStack(spacing: 18) {
            TeamPanel(store: store, wide: true)
            CollabPanel(store: store, wide: true)
        }
        .frame(maxWidth: 652)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 420, alignment: .top)
        .padding(.leading, Self.sidebarWidth)
        .overlay(alignment: .leading) {
            TraitSidebar(store: store)
                .frame(width: Self.sidebarWidth)
                .frame(maxHeight: .infinity)
                .background(palette.sidebar)
        }
    }

    private var line: some View {
        Rectangle().fill(palette.divider).frame(height: 1)
    }
}

private struct BuilderLoadError: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        VStack {
            NoticeView(
                symbol: "exclamationmark.triangle.fill",
                title: "無法載入英雄與羈絆資料",
                message: "\(store.loadError ?? "未知的錯誤。")\n請重新安裝 TFT Helper。錄影功能不受影響。",
                tint: palette.error,
                actionTitle: "再試一次",
                action: { store.load() }
            )
            .frame(maxWidth: 480)
            Spacer()
        }
        .padding(16)
    }
}

import AppKit
import ImageIO
import Observation
import SwiftUI
import TFTHelperCore

/// Item icons for the comps. They are downloaded the first time a comp is
/// opened, never while a game runs or a recording is being made. Without an
/// icon, the name stands alone.
@MainActor
@Observable
final class ItemIconLibrary {
    /// Goes up when there are new icons to show.
    private var revision = 0

    @ObservationIgnored private let icons: ItemIcons?
    @ObservationIgnored private let itemIDs: [String]
    @ObservationIgnored private let mayRequest: @MainActor @Sendable () -> Bool
    @ObservationIgnored private var images: [String: NSImage] = [:]
    @ObservationIgnored private var missing: Set<String> = []
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var isBlocked = false
    @ObservationIgnored private var download: Task<Void, Never>?

    init(catalog: CompCatalog?, mayRequest: @escaping @MainActor @Sendable () -> Bool) {
        icons = catalog.map { ItemIcons(patch: $0.patch) }
        itemIDs = catalog?.items.map(\.id) ?? []
        self.mayRequest = mayRequest
    }

    func image(for itemID: String) -> NSImage? {
        _ = revision
        if let image = images[itemID] { return image }
        guard let icons, !missing.contains(itemID) else { return nil }
        guard let image = Self.thumbnail(icons.fileURL(for: itemID)) else {
            missing.insert(itemID)
            return nil
        }
        images[itemID] = image
        return image
    }

    // MARK: - Downloading

    /// A comp is on screen.
    func load() {
        // Launch argument used by CI, which must not depend on Riot's server: -downloadsItemIcons NO
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "downloadsItemIcons") == nil || defaults.bool(forKey: "downloadsItemIcons") else {
            return
        }
        isWanted = true
        startDownload()
    }

    /// A game that starts stops the download; it goes on after the game.
    func setBlocked(_ blocked: Bool) {
        guard blocked != isBlocked else { return }
        isBlocked = blocked
        if blocked {
            download?.cancel()
            download = nil
        } else {
            startDownload()
        }
    }

    private func startDownload() {
        guard let icons, isWanted, !isBlocked, download == nil, !icons.isComplete else { return }
        download = Task { [weak self, itemIDs, mayRequest] in
            // If it fails, opening another comp or the end of the next game tries again.
            try? await icons.download(
                itemIDs, transport: URLSessionTransport(), mayRequest: mayRequest,
                saved: { [weak self] in self?.savedOne() }
            )
            guard !Task.isCancelled else { return }
            self?.showNew()
            self?.download = nil
        }
    }

    @ObservationIgnored private var unshown = 0

    /// Shows them a few at a time, so the page isn't redrawn for each.
    private func savedOne() {
        unshown += 1
        if unshown >= 10 { showNew() }
    }

    private func showNew() {
        unshown = 0
        missing = []
        revision += 1
    }

    /// Riot's icons are up to 512 pixels wide; the app shows them at 20 points or so.
    private static func thumbnail(_ url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            .map { NSImage(cgImage: $0, size: .zero) }
    }
}

/// An item's icon, or nothing. Decorative: its name is always beside it.
struct ItemIcon: View {
    let itemID: String
    var size: CGFloat = 18
    @Environment(ItemIconLibrary.self) private var icons: ItemIconLibrary?

    var body: some View {
        if let image = icons?.image(for: itemID) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
                .accessibilityHidden(true)
        }
    }
}

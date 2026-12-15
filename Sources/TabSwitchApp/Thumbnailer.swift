import AppKit
import ScreenCaptureKit
import TabSwitchCore

/// Window thumbnails via ScreenCaptureKit (needs Screen Recording).
/// Keeps the last image per window, so the switcher shows something at once
/// and swaps in a fresh capture a moment later.
final class Thumbnailer {
    private var cache: [WindowID: NSImage] = [:]
    private var inFlight = false
    /// Longest side of a capture in pixels: enough for a sharp 2x card.
    private let maxPixels: CGFloat = 560

    /// Asks once at launch; without the grant the switcher shows app icons.
    static func requestAccessIfNeeded() {
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
    }

    func cached(_ id: WindowID) -> NSImage? { cache[id] }

    /// Drop images of windows that no longer exist.
    func prune(validIDs: [WindowID]) {
        let live = Set(validIDs)
        cache = cache.filter { live.contains($0.key) }
    }

    /// Capture `ids` in the background; `onImage` runs on the main thread per window.
    func refresh(_ ids: [WindowID], onImage: @escaping (WindowID, NSImage) -> Void) {
        guard !inFlight, !ids.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        inFlight = true
        let wanted = Set(ids.compactMap { CGWindowID($0.raw) })
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, _ in
            let windows = (content?.windows ?? []).filter { wanted.contains($0.windowID) }
            let group = DispatchGroup()
            for w in windows where w.frame.width > 1 && w.frame.height > 1 {
                group.enter()
                let scale = min(2, self.maxPixels / max(w.frame.width, w.frame.height))
                let config = SCStreamConfiguration()
                config.width = max(1, Int(w.frame.width * scale))
                config.height = max(1, Int(w.frame.height * scale))
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                let filter = SCContentFilter(desktopIndependentWindow: w)
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { cg, _ in
                    if let cg {
                        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                        let id = WindowID(String(w.windowID))
                        DispatchQueue.main.async {
                            self.cache[id] = image
                            onImage(id, image)
                        }
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) { self.inFlight = false }
        }
    }
}

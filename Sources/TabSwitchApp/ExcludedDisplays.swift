import AppKit

/// Displays the switcher ignores: their windows are not listed and the panel is not drawn there.
/// For a display nobody looks at, such as a headless display that scripted test runs use.
/// `defaults write local.tabswitch excludedDisplays -array "NAME"`: case-insensitive substrings of the
/// display name as System Settings → Displays shows it. Read on every refresh and show, no restart needed.
enum ExcludedDisplays {
    private static func names() -> [String] {
        (UserDefaults.standard.array(forKey: "excludedDisplays") as? [String] ?? [])
            .map { $0.lowercased() }.filter { !$0.isEmpty }
    }

    static func isExcluded(_ screen: NSScreen, names: [String]) -> Bool {
        let name = screen.localizedName.lowercased()
        return names.contains { name.contains($0) }
    }

    /// Screens to draw the panel on: `screens` minus excluded ones (all of `screens` if nothing is left).
    static func filter(_ screens: [NSScreen]) -> [NSScreen] {
        let names = names()
        guard !names.isEmpty else { return screens }
        let kept = screens.filter { !isExcluded($0, names: names) }
        return kept.isEmpty ? screens : kept
    }

    /// Bounds of the excluded displays in global CG coordinates (top-left origin, like kCGWindowBounds).
    /// Main thread (NSScreen).
    static func bounds() -> [CGRect] {
        let names = names()
        guard !names.isEmpty else { return [] }
        return NSScreen.screens.filter { isExcluded($0, names: names) }.compactMap { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                .map { CGDisplayBounds($0.uint32Value) }
        }
    }
}

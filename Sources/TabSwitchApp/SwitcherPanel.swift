import AppKit
import TabSwitchCore

/// Horizontal strip of window cards: a thumbnail (app icon until a capture
/// arrives), with the app icon and window title underneath. Wraps into more
/// rows when the cards don't fit the screen width.
final class SwitcherPanel {
    private struct Card {
        let card: NSView
        let thumb: NSImageView
        let icon: NSImageView
        let label: NSTextField
    }

    /// One panel per screen, so the switcher is visible wherever the user is looking.
    /// Panels stay ordered in at alpha 0 between sessions: showing is then an
    /// alpha change, not a window-server order-in on every screen.
    private var panels: [NSPanel] = []
    /// Card views per panel, kept so Tab only moves the highlight instead of rebuilding every screen's views.
    private var cards: [[Card]] = []
    private var shownWindows: [WindowInfo] = []
    private var isShown = false
    /// App icons by pid: NSRunningApplication.icon is slow to fetch on every open.
    private var iconCache: [pid_t: NSImage] = [:]

    /// Thumbnail source; cards show its cached image, if any, when built.
    var thumbnail: (WindowID) -> NSImage? = { _ in nil }

    private let thumbSize = NSSize(width: 220, height: 138)
    private let pad: CGFloat = 8        // inside a card
    private let gap: CGFloat = 6        // between cards
    private let margin: CGFloat = 14    // panel edge
    private let labelHeight: CGFloat = 18
    private var cardSize: NSSize {
        NSSize(width: thumbSize.width + 2 * pad, height: thumbSize.height + labelHeight + 3 * pad)
    }

    /// Show the panel for `windows` with `selectedIndex` highlighted.
    /// Safe to call repeatedly to update the highlight.
    func show(windows: [WindowInfo], selectedIndex: Int) {
        let screens = Self.targetScreens()
        if windows != shownWindows || cards.count != screens.count {
            update(windows: windows, screens: screens)
        }
        cards.forEach { highlight($0, selectedIndex: selectedIndex) }
        if !isShown {
            for (panel, screen) in zip(panels, screens) {
                center(panel, on: screen)
                panel.alphaValue = 1
                panel.displayIfNeeded()
            }
            // Push to the window server now, so the panel is on screen before the
            // caller does further main-thread work (e.g. the open-time refresh).
            CATransaction.flush()
            isShown = true
        }
    }

    func hide() {
        panels.forEach { $0.alphaValue = 0 }
        isShown = false
    }

    /// A fresh thumbnail for `id`: swap it into the visible cards.
    func setThumbnail(_ image: NSImage, for id: WindowID) {
        guard let i = shownWindows.firstIndex(where: { $0.id == id }) else { return }
        for panelCards in cards where i < panelCards.count {
            panelCards[i].thumb.image = image
            panelCards[i].thumb.imageScaling = .scaleProportionallyUpOrDown
        }
    }

    /// Put `windows` into every screen's panel. Same card count: refill the
    /// existing cards in place. Otherwise rebuild the content views.
    private func update(windows: [WindowInfo], screens: [NSScreen]) {
        while panels.count < screens.count {
            let panel = makePanel()
            panel.alphaValue = isShown ? 1 : 0  // screen plugged in mid-session
            panels.append(panel)
        }
        while panels.count > screens.count { panels.removeLast().orderOut(nil) }

        let icons = windows.map(icon(for:))
        if cards.count == screens.count, cards.allSatisfy({ $0.count == windows.count }) {
            for panelCards in cards {
                // Touch only cards that changed: each assignment invalidates and redraws.
                for (i, c) in panelCards.enumerated() where i >= shownWindows.count || shownWindows[i] != windows[i] {
                    fill(c, window: windows[i], icon: icons[i])
                }
            }
        } else {
            cards = []
            for (panel, screen) in zip(panels, screens) {
                // An NSView can only live in one window, so each panel gets its own content.
                let (content, panelCards) = makeContent(windows: windows, icons: icons, screen: screen)
                cards.append(panelCards)
                panel.setContentSize(content.frame.size)
                panel.contentView = content
                center(panel, on: screen)
            }
        }
        shownWindows = windows
    }

    private func fill(_ c: Card, window: WindowInfo, icon: NSImage?) {
        c.icon.image = icon
        c.label.stringValue = Self.text(window)
        if let image = thumbnail(window.id) {
            c.thumb.image = image
            c.thumb.imageScaling = .scaleProportionallyUpOrDown
        } else {
            c.thumb.image = icon  // placeholder until a capture arrives
            c.thumb.imageScaling = .scaleProportionallyDown
        }
        c.thumb.alphaValue = window.isMinimized ? 0.5 : 1
    }

    private func highlight(_ panelCards: [Card], selectedIndex: Int) {
        for (i, c) in panelCards.enumerated() {
            let selected = i == selectedIndex
            c.card.layer?.backgroundColor = selected ? NSColor.selectedContentBackgroundColor.cgColor : nil
            c.label.textColor = selected ? .selectedMenuItemTextColor : .labelColor
        }
    }

    private func icon(for window: WindowInfo) -> NSImage? {
        if let cached = iconCache[window.pid] { return cached }
        let icon = NSRunningApplication(processIdentifier: window.pid)?.icon
        iconCache[window.pid] = icon  // shortcut: never evicted; pids of quit apps linger, fine for a personal tool
        return icon
    }

    /// Every screen by default, minus ExcludedDisplays. `defaults write local.tabswitch allScreens -bool false`
    /// limits it to the active screen (read on each show, no restart needed).
    private static func targetScreens() -> [NSScreen] {
        if UserDefaults.standard.object(forKey: "allScreens") as? Bool ?? true { return ExcludedDisplays.filter(NSScreen.screens) }
        return NSScreen.main.map { [$0] } ?? Array(ExcludedDisplays.filter(NSScreen.screens).prefix(1))
    }

    private static func text(_ w: WindowInfo) -> String { w.title.isEmpty ? w.appName : w.title }

    private func makeContent(windows: [WindowInfo], icons: [NSImage?], screen: NSScreen) -> (NSView, [Card]) {
        let card = cardSize
        let maxWidth = screen.visibleFrame.width * 0.92 - 2 * margin
        let columns = max(1, min(windows.count, Int((maxWidth + gap) / (card.width + gap))))
        let rows = max(1, (windows.count + columns - 1) / columns)
        let width = CGFloat(columns) * card.width + CGFloat(columns - 1) * gap + 2 * margin
        let height = CGFloat(rows) * card.height + CGFloat(rows - 1) * gap + 2 * margin

        let content = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        content.material = .hudWindow
        content.blendingMode = .behindWindow
        content.state = .active
        content.wantsLayer = true
        content.layer?.cornerRadius = 16
        content.layer?.masksToBounds = true

        var panelCards: [Card] = []
        for (i, w) in windows.enumerated() {
            let col = i % columns, row = i / columns
            let x = margin + CGFloat(col) * (card.width + gap)
            let y = height - margin - CGFloat(row + 1) * card.height - CGFloat(row) * gap
            let view = NSView(frame: NSRect(x: x, y: y, width: card.width, height: card.height))
            view.wantsLayer = true
            view.layer?.cornerRadius = 10

            let thumb = NSImageView(frame: NSRect(x: pad, y: 2 * pad + labelHeight, width: thumbSize.width, height: thumbSize.height))
            thumb.imageAlignment = .alignCenter
            view.addSubview(thumb)

            let icon = NSImageView(frame: NSRect(x: pad, y: pad, width: labelHeight, height: labelHeight))
            view.addSubview(icon)

            let label = NSTextField(labelWithString: "")
            label.frame = NSRect(x: pad + labelHeight + 6, y: pad, width: thumbSize.width - labelHeight - 6, height: labelHeight)
            label.lineBreakMode = .byTruncatingTail
            label.font = .systemFont(ofSize: 12, weight: .medium)
            view.addSubview(label)

            content.addSubview(view)
            let c = Card(card: view, thumb: thumb, icon: icon, label: label)
            fill(c, window: w, icon: icons[i])
            panelCards.append(c)
        }
        return (content, panelCards)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 100),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        // Always ordered in but invisible when idle: must never catch clicks,
        // and must follow the user to every Space / full-screen app.
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        return panel
    }

    private func center(_ panel: NSPanel, on screen: NSScreen) {
        let frame = screen.frame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(
            x: frame.midX - size.width / 2,
            y: frame.midY - size.height / 2
        ))
    }
}

import AppKit
import ApplicationServices
import TabSwitchCore

enum Focuser {
    /// Focus the window identified by `id`. Returns true on success.
    @discardableResult
    static func focus(_ id: WindowID, pid: pid_t, using elements: [WindowID: AXUIElement]) -> Bool {
        // No AX element: the window is on another Space (desktop or full screen).
        guard let window = elements[id] else {
            // Front process + key window, then raise through an AX element found
            // by brute force: the raise is what makes macOS switch to the Space.
            guard let wid = CGWindowID(id.raw) else { return false }
            let fronted = SkyLight.focus(window: wid, pid: pid)
            let t = CFAbsoluteTimeGetCurrent()
            let remote = AXRemote.window(pid: pid, wid: wid)
            testLog(String(format: "other-Space focus wid=%u skylight=%d axRemote=%d lookup %.1fms", wid, fronted ? 1 : 0, remote == nil ? 0 : 1, (CFAbsoluteTimeGetCurrent() - t) * 1000))
            if let remote {
                AXUIElementPerformAction(remote, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(remote, kAXMainAttribute as CFString, kCFBooleanTrue)
            } else {
                NSRunningApplication(processIdentifier: pid)?.activate(options: [])
            }
            return fronted
        }

        // Validate the element still exists by reading any attribute.
        var probe: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXRoleAttribute as CFString, &probe) == .success else {
            return false
        }

        // Un-minimize if needed.
        var minimized: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized) == .success,
           (minimized as? Bool) == true {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }

        // Raise the window and make it main/focused.
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)

        // Activate the owning app so the window comes to the foreground.
        var pidValue: pid_t = 0
        if AXUIElementGetPid(window, &pidValue) == .success,
           let app = NSRunningApplication(processIdentifier: pidValue) {
            app.activate(options: [])
        }
        return true
    }
}

import ApplicationServices
import CoreGraphics

// Private but long-stable API (used by AltTab and others) to get a window's
// CGWindowID from its AXUIElement. Gives us a stable per-window identifier.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ identifier: UnsafeMutablePointer<CGWindowID>) -> AXError

// Window server (SkyLight) calls, also used by AltTab. CGS* are re-exported by
// CoreGraphics; the SLPS* ones are looked up at runtime so no private framework
// has to be linked.
@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> Int32

/// Spaces a window belongs to (mask 7 = all spaces). Empty for helper and
/// off-screen buffer windows, which makes it a good "real window" test.
@_silgen_name("CGSCopySpacesForWindows")
func CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ windowIDs: CFArray) -> Unmanaged<CFArray>?

enum SkyLight {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEvent = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias PSNForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias IsOrderedIn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Bool>) -> CGError
    private static let isOrderedInFn = dlsym(handle, "SLSWindowIsOrderedIn").map { unsafeBitCast($0, to: IsOrderedIn.self) }

    /// False for windows an app closed but kept alive (e.g. a SwiftUI settings
    /// window): they still belong to a Space but aren't drawn anywhere.
    /// Windows on other Spaces stay ordered in. True if the call is missing.
    static func isOrderedIn(_ wid: CGWindowID, cid: Int32) -> Bool {
        guard let isOrderedInFn else { return true }
        var orderedIn = false
        return isOrderedInFn(cid, wid, &orderedIn) == .success ? orderedIn : true
    }

    private static let setFront = dlsym(handle, "_SLPSSetFrontProcessWithOptions").map { unsafeBitCast($0, to: SetFront.self) }
    private static let postEvent = dlsym(handle, "SLPSPostEventRecordTo").map { unsafeBitCast($0, to: PostEvent.self) }
    private static let psnForPID = dlsym(dlopen(nil, RTLD_LAZY), "GetProcessForPID").map { unsafeBitCast($0, to: PSNForPID.self) }

    /// Bring one specific window of `pid` to the front, switching to its Space
    /// (desktop or full-screen) if needed. Works without an AX element.
    @discardableResult
    static func focus(window wid: CGWindowID, pid: pid_t) -> Bool {
        guard let setFront, let postEvent, let psnForPID else { return false }
        var psn = ProcessSerialNumber()
        guard psnForPID(pid, &psn) == noErr else { return false }
        guard setFront(&psn, wid, 0x200) == .success else { return false }  // 0x200: user generated
        // Make it the key window: two synthetic window-server events (AltTab's recipe).
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        withUnsafeBytes(of: wid) { for (i, b) in $0.enumerated() { bytes[0x3c + i] = b } }
        for i in 0x20..<0x30 { bytes[i] = 0xff }
        bytes[0x08] = 0x01
        _ = postEvent(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = postEvent(&psn, &bytes)
        return true
    }
}

// AX elements for windows on other Spaces: the app's AX window list leaves them
// out, but an element can be built from a remote token (pid, 0, "coco", element
// id) and matched by CGWindowID. Brute force over element ids, as AltTab does.
@_silgen_name("_AXUIElementCreateWithRemoteToken")
func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

enum AXRemote {
    static func window(pid: pid_t, wid: CGWindowID, maxElementID: UInt64 = 2000) -> AXUIElement? {
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: UInt32(0x636f636f)) { Data($0) })
        for elementID in UInt64(0)..<maxElementID {
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
            guard let element = _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue() else { continue }
            var found = CGWindowID(0)
            if _AXUIElementGetWindow(element, &found) == .success, found == wid { return element }
        }
        return nil
    }
}

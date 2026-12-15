# tab-switch fork, branch `local`

Fork of [Zappendusta/tab-switch](https://github.com/Zappendusta/tab-switch) (MIT), based on upstream 86ae806 (2026-10-15). This file is about the code; how it is deployed on any particular machine is not tracked here.

## Code map

| File | What | Fork? |
|---|---|---|
| `HotkeyTap.swift` | Event tap: swallows ⌘Tab / ⌥Tab, drives next/prev/commit/cancel | upstream |
| `MRUTracker.swift`, `TabSwitchCore/` | Most-recently-used order, switcher state, scopes | upstream |
| `AXWindowSource.swift` | Window list: AX windows of the current Space (upstream) + `otherSpaceWindows` from the window server (fork) | both |
| `AXPrivate.swift` | `_AXUIElementGetWindow` (upstream); CGS/SkyLight calls, `SkyLight.focus`, `isOrderedIn`, `AXRemote` (fork) | both |
| `Focuser.swift` | AX raise for current-Space windows (upstream); other-Space path (fork) | both |
| `SwitcherPanel.swift` | Horizontal thumbnail cards (rewritten; upstream is a text list) | fork |
| `Thumbnailer.swift` | ScreenCaptureKit captures, cache per window | fork |
| `ExcludedDisplays.swift` | Displays to ignore (`excludedDisplays` default) | fork |
| `AppController.swift` | Wiring, 1 s background refresh, test hooks (`peek`, `focus`, `dump`) | both |
| `local/` | `install.sh`, `peek.sh`, `focus.sh`, `dump.sh` | fork |

About 330 of the ~1,125 lines in `Sources/` come from the fork.

## Changes

1. **Thumbnail cards:** horizontal cards (preview, app icon, window title) that wrap into rows. Captured with ScreenCaptureKit each time the switcher opens; the cached capture (or the app icon) shows at once and fresh ones swap in. Needs Screen Recording; without it the cards show icons. Minimum macOS 14.
2. **Other Spaces:** AX only sees the current Space, so windows on other desktops and full-screen Spaces come from `CGWindowListCopyWindowInfo` + `CGSCopySpacesForWindows`: layer 0, titled (titles need Screen Recording), at least 100×100, member of a Space, not already found by AX. They can't be captured while on another Space (ScreenCaptureKit error -3811), so they show their last preview or the app icon.
3. **Space switching:** focusing an other-Space window = SkyLight `_SLPSSetFrontProcessWithOptions` (mode 0x200) + two `SLPSPostEventRecordTo` key-window events + AX raise through an element from `_AXUIElementCreateWithRemoteToken` (token: pid, 0, `0x636f636f`, element id 0..<2000, matched by CGWindowID; ~2–7 ms). The same approach AltTab uses. Without the AX raise, keyboard focus moves but the screen stays on the old Space. If no element is found it falls back to `NSRunningApplication.activate`.
4. **Ghost windows:** other-Space windows must be ordered in (`SLSWindowIsOrderedIn`). Apps keep closed windows alive (e.g. a SwiftUI settings window that still belongs to a Space but isn't drawn); without this check they show up as cards that can't be focused.
5. **Excluded displays:** `defaults write local.tabswitch excludedDisplays -array "NAME"` (case-insensitive substrings of the display name). Windows centred on such a display are dropped from the list (so they get no card, no capture and no MRU slot), and the panel isn't drawn there. For a display nobody looks at, such as a headless one used by scripted test runs. `ExcludedDisplays.swift`; read on each refresh, no restart.

SkyLight symbols are looked up with `dlsym` at runtime, so no private framework is linked; a missing symbol disables that feature instead of crashing.

## Build and install

`local/install.sh`: release build, signs with an "Apple Development" certificate from the login keychain (a stable signature keeps the Accessibility and Screen Recording grants across rebuilds), copies to `/Applications`, then starts or restarts the LaunchAgent `local.tabswitch`. Signing needs an unlocked login keychain; over SSH it fails with `errSecInternalComponent`.

## Test hooks

They talk to the running app through distributed notifications, so nothing is typed on the keyboard. Output goes to the test log: `defaults write local.tabswitch testLogPath /path/to/file.log` (default: `tab-switch-test.log` in the app's temp directory).

- `local/dump.sh`: current window list (id, app, title, AX element yes/no).
- `local/peek.sh`: shows the switcher for 2 s, e.g. for `screencapture -x`.
- `local/focus.sh <CGWindowID>`: focus a window as if picked. Other-Space focuses also log whether SkyLight and the AX lookup worked. Check the result with `CGSCopyManagedDisplaySpaces` (current Space per display) and the frontmost app.

## Ideas not done

- Previews for other-Space windows (would need capturing them while visible, e.g. on Space change).
- The 1 s polling refresh is unchanged from upstream.

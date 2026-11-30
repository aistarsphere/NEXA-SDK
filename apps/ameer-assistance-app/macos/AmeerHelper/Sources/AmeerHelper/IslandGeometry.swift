import AppKit

// Shared by the helper (standby pill) and the AMEER app (expanded island):
// the Runner target compiles this same file. Keep it AppKit-only.

/// Distributed-notification names between AMEER and its helper.
enum AmeerIPC {
    /// App -> helper: a voice session started (helper releases the mic).
    static let voiceSessionStarted = Notification.Name("com.nexa.ameer.voiceSessionStarted")
    /// App -> helper: the voice session ended (helper listens again).
    static let voiceSessionEnded = Notification.Name("com.nexa.ameer.voiceSessionEnded")
    /// Helper -> running app: a wake (userInfo: source, display). A cold
    /// start uses the ameer://wake URL instead.
    static let wake = Notification.Name("com.nexa.ameer.wake")
    /// Helper -> app: end the current conversation (menu-bar command).
    static let endSession = Notification.Name("com.nexa.ameer.endSession")
    /// App -> helper: stop the helper (user quit from the app).
    static let helperQuit = Notification.Name("com.nexa.ameer.helperQuit")
    static let appBundleId = "com.nexa.ameer"
    static let helperBundleId = "com.nexa.ameer.helper"
}

/// Where the island sits: around the physical notch on a screen with one,
/// else top-centre just under the menu bar.
struct IslandAnchor: Equatable {
    /// The notch in screen coordinates (nil: no notch on this screen).
    let notch: NSRect?
    /// The island's top edge (screen coordinates, y grows upwards).
    let top: CGFloat
    let centerX: CGFloat
    let displayID: CGDirectDisplayID

    static func of(_ screen: NSScreen) -> IslandAnchor {
        let f = screen.frame
        let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        let inset = screen.safeAreaInsets.top
        if inset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            // auxiliary areas are in screen coordinates on current macOS;
            // tolerate either convention.
            let lx = left.maxX < f.minX || left.maxX > f.maxX ? f.minX + left.maxX : left.maxX
            let rx = right.minX < f.minX || right.minX > f.maxX ? f.minX + right.minX : right.minX
            let notch = NSRect(x: lx, y: f.maxY - inset, width: rx - lx, height: inset)
            return IslandAnchor(notch: notch, top: f.maxY, centerX: notch.midX, displayID: id)
        }
        // No notch: below the menu bar (visibleFrame excludes it).
        return IslandAnchor(notch: nil, top: screen.visibleFrame.maxY - 6, centerX: f.midX, displayID: id)
    }

    /// A frame of `size` hanging from the anchor, centred.
    func frame(_ size: NSSize) -> NSRect {
        NSRect(x: (centerX - size.width / 2).rounded(), y: top - size.height,
               width: size.width, height: size.height)
    }

    static func screenWithMouse() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func screen(displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { IslandAnchor.of($0).displayID == displayID }
    }
}

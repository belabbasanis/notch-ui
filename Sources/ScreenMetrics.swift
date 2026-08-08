//
//  ScreenMetrics.swift
//
//  Everything that depends on the physical display: how big the real notch is,
//  which screen we should be drawing on, and a stable identifier for a screen
//  so state survives display reconfiguration.
//

import AppKit

// MARK: - Fixed canvas size

/// The window never resizes. It is a fixed, transparent canvas large enough to
/// contain the notch in its most expanded state; the SwiftUI content animates
/// its own frame inside it.
///
/// Animating the NSWindow frame instead would cost you the spring curve and
/// introduce visible tearing at the screen edge. Do not do it.
enum NotchMetrics {
    /// Size of the host window. Must exceed `openSize` in both dimensions with
    /// room to spare for shadows and gesture overshoot.
    static let windowSize = CGSize(width: 700, height: 320)

    /// Size of the notch content when expanded. Sized to `RacePanel`: notch
    /// clearance on top, a 118pt circuit trace, and three standings rows.
    static let openSize = CGSize(width: 520, height: 190)

    /// Fallback closed size on Macs with no physical notch (external displays,
    /// pre-2021 hardware). Roughly matches a 14" MacBook Pro notch.
    static let fallbackClosedSize = CGSize(width: 185, height: 32)

    /// How far the collapsed pill grows on each side while a session is live.
    ///
    /// Nothing can be drawn over the physical notch, so live content has to
    /// live in the strips either side of it. At rest those strips are zero
    /// wide; this is what makes room for the phase badge on the left and the
    /// clock and bubble on the right.
    static let liveEarWidth: CGFloat = 78

    /// Corner radii for each state. The concave top radius grows a little when
    /// open so the flare into the screen edge stays proportional.
    static let closedRadii = (top: CGFloat(6), bottom: CGFloat(14))
    static let openRadii = (top: CGFloat(12), bottom: CGFloat(24))
}

// MARK: - Screen identification

extension NSScreen {

    /// A stable identifier that survives sleep, reconnection and reordering.
    /// `NSScreen` instances themselves are recreated on reconfiguration, so
    /// never key state off the object.
    var displayUUID: String? {
        guard let number = deviceDescription[
            NSDeviceDescriptionKey("NSScreenNumber")
        ] as? NSNumber else { return nil }

        let displayID = CGDirectDisplayID(number.uint32Value)
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID) else { return nil }

        return CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String
    }

    static func screen(withUUID uuid: String?) -> NSScreen? {
        guard let uuid else { return nil }
        return screens.first { $0.displayUUID == uuid }
    }

    /// True when the display has a hardware notch.
    var hasPhysicalNotch: Bool {
        safeAreaInsets.top > 0
    }

    /// Measured size of the physical notch.
    ///
    /// The reliable way to get the *width* is to subtract the two auxiliary
    /// top areas (the usable menu bar strips either side of the notch) from the
    /// full screen width. `safeAreaInsets.top` gives the height.
    ///
    /// Returns `NotchMetrics.fallbackClosedSize` on displays without a notch,
    /// so the app still renders a sensible pill on external monitors.
    var notchSize: CGSize {
        guard hasPhysicalNotch,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea
        else {
            return NotchMetrics.fallbackClosedSize
        }

        let width = frame.width - left.width - right.width
        guard width > 0 else { return NotchMetrics.fallbackClosedSize }

        return CGSize(width: width, height: safeAreaInsets.top)
    }
}

/// Closed size for a given screen, by UUID. Falls back to the main screen.
func closedNotchSize(screenUUID: String? = nil) -> CGSize {
    let screen = NSScreen.screen(withUUID: screenUUID) ?? NSScreen.main
    return screen?.notchSize ?? NotchMetrics.fallbackClosedSize
}

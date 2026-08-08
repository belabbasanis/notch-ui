//
//  NotchWindow.swift
//
//  The host window. Three things matter here and nothing else does:
//
//  1. It is a FIXED-SIZE transparent canvas. It is created once at
//     `NotchMetrics.windowSize` and never resized. All expansion happens as a
//     SwiftUI frame change inside it.
//  2. It is a non-activating panel, so interacting with it does not steal
//     focus from whatever app the user is actually working in.
//  3. It floats above the menu bar and follows the user across Spaces.
//
//  On (3): this uses only public API. `.statusBar + 2` sits above the menu bar
//  in normal use. It does NOT cover every case — notably it will be occluded by
//  native-fullscreen apps and by some system UI. boring.notch solves that with
//  a private SkyLight call (`CGSSpace(level: .max)`), which is also why it can
//  never be sandboxed or shipped on the App Store. Start public; reach for the
//  private path only if you hit a case you actually care about.
//

import AppKit
import SwiftUI

final class NotchWindow: NSPanel {

    init<Content: View>(content: Content) {
        super.init(
            contentRect: NSRect(origin: .zero, size: NotchMetrics.windowSize),
            // .nonactivatingPanel is the load-bearing flag: it lets the panel
            // take mouse input without activating the app.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Transparent chrome — the SwiftUI content draws the only visible pixels.
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false

        // Above the menu bar, but below things like screen savers.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)

        // Follow the user across Spaces; never join Mission Control or the
        // window cycle; never participate in native fullscreen.
        collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .fullScreenNone,
            .ignoresCycle
        ]

        // Cosmetic hygiene for a window that should feel like part of the OS.
        isMovable = false
        isMovableByWindowBackground = false
        isRestorable = false
        hidesOnDeactivate = false
        animationBehavior = .none

        contentView = NSHostingView(rootView: content)
    }

    // A borderless panel refuses key status by default. We want it, so that
    // SwiftUI controls inside the expanded notch are actually usable.
    override var canBecomeKey: Bool { true }

    // But never main — this is an accessory surface, not a document window.
    override var canBecomeMain: Bool { false }

    /// Pin to the top-center of a screen. Called on launch and on every display
    /// reconfiguration.
    func position(on screen: NSScreen) {
        let screenFrame = screen.frame
        setFrameOrigin(
            NSPoint(
                x: screenFrame.midX - frame.width / 2,
                y: screenFrame.maxY - frame.height
            )
        )
    }
}

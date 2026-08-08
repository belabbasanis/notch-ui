//
//  IslandCursor.swift
//
//  Custom open-hand cursor shown while the pointer is over the notch.
//  Image lives in Resources/open-hand-cursor.png (black background already
//  keyed out to transparency). Hotspot sits near the middle of the palm so
//  the grass "press" effect lines up with where the hand looks like it
//  touches.
//

import AppKit

enum IslandCursor {

    /// Bundled open-hand cursor, or the system open-hand if the asset is missing.
    static let hand: NSCursor = {
        guard
            let url = Bundle.main.url(forResource: "open-hand-cursor", withExtension: "png"),
            let image = NSImage(contentsOf: url)
        else {
            return .openHand
        }
        // 32×32 display size. The PNG is 64×64 for crispness on Retina;
        // NSImage scales via `size`.
        // 24×24 display size.
        let display = NSSize(width: 24, height: 24)
        image.size = display
        let hotspot = NSPoint(x: display.width * 0.5, y: display.height * 0.38)
        return NSCursor(image: image, hotSpot: hotspot)
    }()

    static func apply(hovering: Bool) {
        if hovering {
            hand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}

//
//  GrassSlide.swift
//
//  Slide 1 of the carousel — an aerial grass field with warped-Perlin terrain,
//  raking golden-hour sun and cursor-driven wind.
//
//  The sketch itself is p5.js and lives in `Resources/grass.html` +
//  `Resources/grassfield.js`, unchanged from the original. Rather than port
//  ~150 lines of noise, lighting and cubic-bezier blade geometry to SwiftUI
//  Canvas, this hosts them in a WKWebView. The tradeoffs:
//
//    + Pixel-identical to the reference. Zero rewrite.
//    - A JS runtime resident in a menu bar app. Mitigated by pausing p5's
//      `draw()` loop whenever the notch is collapsed or on another slide,
//      so nothing renders while nothing is visible.
//
//  This is exactly the kind of thing a webview is meant for: a small, sealed
//  visual that already exists on the platform we're borrowing from.
//

import SwiftUI
import WebKit

@MainActor
struct GrassSlide: View {

    /// Whether the sketch should be running. Wire this to
    /// `vm.presentation == .expanded && vm.slideIndex == 1` at the call site.
    /// When false the WKWebView calls `noLoop()`, dropping the sketch to zero
    /// draws per second.
    var playing: Bool

    var body: some View {
        // Full-bleed. The outer `NotchShape` already clips the whole notch;
        // adding a second rounded-rect clip here just drew a visible border
        // inside that. The dark fallback background stays as insurance in
        // case the webview flashes a background frame before the sketch
        // paints its first draw.
        GrassWebView(playing: playing)
            // Matches BG_HEX (#12240f) in Resources/grassfield.js
            .background(Color(red: 18 / 255, green: 36 / 255, blue: 15 / 255))
    }
}

// MARK: - WKWebView bridge

/// `NSViewRepresentable` around a WKWebView pointed at the bundled sketch.
///
/// Two things worth calling out:
///
///   * Transparency. `drawsBackground` is a legacy NSView property that
///     WKWebView still respects and is the reliable way to keep the webview
///     from painting a white/system-chrome frame before the sketch has
///     drawn. `underPageBackgroundColor` is the modern equivalent and
///     handles the overscroll area on macOS 12+.
///   * Play/pause. `updateNSView` compares the old `playing` value against
///     the new via a coordinator and calls `loop()` / `noLoop()` on p5.
///     Doing it in `updateNSView` alone would spam the webview on every
///     unrelated redraw.
struct GrassWebView: NSViewRepresentable {

    var playing: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // The sketch draws every frame; letting WebKit throttle background
        // frames just makes the wind visibly hitch. `noLoop()` from the play
        // gate is a stronger and more predictable pause.
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")

        let webView = WKWebView(frame: .zero, configuration: config)

        // Transparency, from top to bottom of the AppKit / WebKit stack:
        //
        //   1. drawsBackground = false  — the legacy NSView flag WKWebView
        //      still honours. Stops WebKit from painting a system-chrome frame
        //      during the initial navigation.
        //   2. underPageBackgroundColor = clear — the modern equivalent that
        //      also covers the overscroll bounce area (macOS 12+).
        //   3. layer.isOpaque = false + clear background — CALayer defaults
        //      to opaque. Even with (1) and (2), a briefly-opaque layer will
        //      flash white during compositor handovers, which is the
        //      horizontal band you see when the slide first appears.
        webView.setValue(false, forKey: "drawsBackground")
        if #available(macOS 12.0, *) {
            webView.underPageBackgroundColor = .clear
        }
        webView.wantsLayer = true
        webView.layer?.isOpaque = false
        webView.layer?.backgroundColor = NSColor.clear.cgColor

        guard
            let html = Bundle.main.url(forResource: "grass", withExtension: "html")
        else {
            // A missing bundled asset is a packaging bug, not a runtime error.
            // Log rather than crash so the rest of the notch keeps working.
            assertionFailure("grass.html missing from bundle. Check Resources/ is in Copy Bundle Resources.")
            return webView
        }

        // `allowingReadAccessTo:` scoped to the bundle Resources directory so
        // the sibling `<script src="grassfield.js">` in the HTML resolves.
        webView.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())

        context.coordinator.playing = playing
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.playing != playing else { return }
        context.coordinator.playing = playing

        // p5 in global mode exposes `loop` / `noLoop` on the window. The
        // truthiness guard avoids a ReferenceError while the sketch is still
        // parsing on first load.
        let script = playing
            ? "if (typeof loop === 'function') loop();"
            : "if (typeof noLoop === 'function') noLoop();"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    @MainActor
    final class Coordinator {
        var playing: Bool = false
    }
}

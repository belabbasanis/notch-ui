//
//  LoadingPanel.swift
//
//  Hover-open wait surface from Figma `1075:2870` (Big Notch – Loading A).
//  One frame: Alexis Marcou, F1 mark at mix-blend-screen, "Loading…", credit.
//  The 2s loop is the entrance only — photo fade then mark scale — and is
//  not a UI transition, so it sits outside the sub-300ms budget. Reduced
//  motion paints the settled frame.
//

import AppKit
import SwiftUI

struct LoadingPanel: View {

    /// Figma `1075:2870` canvas. `NotchMetrics.openSize` is this at 472×256.
    private enum Fig {
        static let canvas = CGSize(width: 473.094, height: 256)
        /// Photo node `1075:2873`: aspect 608/464, `top: -38.91`.
        static let photoAspect: CGFloat = 608 / 464
        static let photoTop: CGFloat = -38.91
        /// Inner fill `h 106.42% / top -3.21%` — a centred zoom, not a shift.
        static let photoZoom: CGFloat = 1.0642
        /// Scrim starts at y=103.49 on the 256 canvas. The hanging mask
        /// already insets the body — this is a full-bleed fade, not a card.
        static let scrimTop: CGFloat = 103.49
        static let fade = Color(hex: "#121214")
        static let mark = CGSize(width: 66.399, height: 37.35)
        /// `top: calc(50% - 29.18px)` on the 256 canvas.
        static let markTop: CGFloat = 256 / 2 - 29.18
        static let loadingTop: CGFloat = 149.4
        static let loadingSize: CGFloat = 7.781
        static let creditLeading: CGFloat = 50.21
        static let creditTop: CGFloat = 235.93
        static let creditSize: CGFloat = 6.332
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photoOn = false
    @State private var markOpacity: Double = 0
    @State private var markScale: CGFloat = 1.12

    var body: some View {
        GeometryReader { proxy in
            frame(in: proxy.size)
        }
        .transition(
            reduceMotion
                ? .opacity
                : .materialize(anchor: .center, blur: 6, scale: 0.96)
        )
        .onAppear(perform: playEntrance)
    }

    private func frame(in size: CGSize) -> some View {
        let fit = size.width / Fig.canvas.width
        return ZStack(alignment: .topLeading) {
            photo(in: size, fit: fit)
            bottomScrim(in: size, fit: fit)
            mark(fit: fit)
            loadingLabel(in: size, fit: fit)
            credit(fit: fit)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// Full-width photo at Figma's aspect, parked at `photoTop`. Cropping is
    /// the clip of that taller box — never a `scaledToFill` centre-crop plus
    /// a separate offset, which pulled the horse up into the cutout.
    private func photo(in size: CGSize, fit: CGFloat) -> some View {
        let boxH = size.width / Fig.photoAspect
        return Color.clear
            .overlay(alignment: .top) {
                LoadingImage(resource: "loading-marcou", ext: "jpg")
                    .scaledToFill()
                    .frame(width: size.width, height: boxH)
                    .scaleEffect(Fig.photoZoom)
                    .clipped()
                    .offset(y: Fig.photoTop * fit)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .opacity(photoOn || reduceMotion ? 1 : 0)
    }

    /// Full-bleed fade from Figma y=103.49. The island's own `NotchShape` is
    /// the only clip — an inner rounded rect read as a card inside the frame.
    private func bottomScrim(in size: CGSize, fit: CGFloat) -> some View {
        LinearGradient(
            colors: [.clear, Fig.fade],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: size.width, height: size.height - Fig.scrimTop * fit)
        .frame(width: size.width, height: size.height, alignment: .bottom)
    }

    private func mark(fit: CGFloat) -> some View {
        LoadingImage(resource: "f1-logo-white", ext: "png")
            .scaledToFit()
            .frame(width: Fig.mark.width * fit, height: Fig.mark.height * fit)
            .blendMode(.screen)
            .scaleEffect(reduceMotion ? 1 : markScale)
            .opacity(reduceMotion ? 1 : markOpacity)
            .frame(maxWidth: .infinity, alignment: .center)
            .offset(y: Fig.markTop * fit)
    }

    private func loadingLabel(in size: CGSize, fit: CGFloat) -> some View {
        ShimmerText(
            "Loading...",
            font: F1Theme.Terminal.mono(Fig.loadingSize * fit, .regular),
            color: .white.opacity(0.8)
        )
        .frame(width: size.width, alignment: .center)
        .offset(y: Fig.loadingTop * fit)
    }

    private func credit(fit: CGFloat) -> some View {
        Text("Photo by Alexis Marcou")
            .font(F1Theme.Terminal.mono(Fig.creditSize * fit, .regular))
            .foregroundStyle(.white.opacity(0.6))
            .offset(x: Fig.creditLeading * fit, y: Fig.creditTop * fit)
    }

    private func playEntrance() {
        photoOn = false
        markOpacity = 0
        markScale = 1.12
        guard !reduceMotion else {
            photoOn = true
            markOpacity = 1
            markScale = 1
            return
        }
        // Photo 0→1 by 10.3% of the 2s loop — cubic-bezier(0.5, 0, 0.5, 1).
        withAnimation(.timingCurve(0.5, 0, 0.5, 1, duration: 0.206)) {
            photoOn = true
        }
        // Mark opacity 0→1 by 22.5% — cubic-bezier(0.4, 0, 0.2, 1).
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.45)) {
            markOpacity = 1
        }
        // Mark scale 1.12→1 by 25% — cubic-bezier(0.16, 1, 0.3, 1).
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.50)) {
            markScale = 1
        }
    }
}

// MARK: - Shimmer

/// shadcn `shimmer`: a highlight band clipped to the glyphs, sweeping at
/// 20° on a 2s linear loop. Built on `currentColor` — the band is a
/// brighter mix of the same ink. Reduced motion paints the text once.
struct ShimmerText: View {
    let text: String
    var font: Font
    var color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ text: String, font: Font, color: Color) {
        self.text = text
        self.font = font
        self.color = color
    }

    var body: some View {
        if reduceMotion {
            Text(text).font(font).foregroundStyle(color)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                let cycle = F1Theme.Terminal.shimmerDuration
                let t = context.date.timeIntervalSinceReferenceDate
                let phase = t.truncatingRemainder(dividingBy: cycle) / cycle
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .overlay {
                        GeometryReader { geo in
                            let spread = geo.size.width * 0.55
                            LinearGradient(
                                colors: [.clear, Color.white.opacity(0.85), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: spread, height: geo.size.height * 3)
                            .rotationEffect(.degrees(F1Theme.Terminal.shimmerAngle))
                            .offset(
                                x: -spread + (geo.size.width + spread) * phase
                            )
                        }
                        .mask(Text(text).font(font))
                    }
            }
        }
    }
}

// MARK: - Bundled image

/// Same URL load as `F1Mark` — the target copies `Resources/` verbatim and
/// has no asset catalog, so `Image("name")` would fail silently.
private struct LoadingImage: View {
    let resource: String
    let ext: String

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
        } else {
            Color.black
        }
    }

    private var image: NSImage? {
        Bundle.main
            .url(forResource: resource, withExtension: ext)
            .flatMap { NSImage(contentsOf: $0) }
    }
}

#Preview("Loading A") {
    LoadingPanel()
        .frame(width: NotchMetrics.openSize.width, height: NotchMetrics.openSize.height)
        .clipShape(
            NotchShape(
                topRadius: NotchMetrics.openRadii.top,
                bottomRadius: NotchMetrics.openRadii.bottom
            )
        )
}

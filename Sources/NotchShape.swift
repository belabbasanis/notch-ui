//
//  NotchShape.swift
//
//  A shape whose top corners curve *outward* into the screen edge (concave)
//  and whose bottom corners are conventional rounded corners (convex).
//
//  Both radii are animatable, so the shape morphs smoothly when the notch
//  expands. That is the whole point of implementing `animatableData` here —
//  without it the corner radii snap between states while the frame animates.
//
//  Coordinate note: SwiftUI's y axis points down, so `minY` is the top edge
//  (flush against the physical screen edge) and `maxY` is the bottom.
//

import SwiftUI

struct NotchShape: Shape {

    /// Radius of the two concave corners at the top, where the shape meets
    /// the screen edge. Small values (4–10) read as a hardware notch.
    var topRadius: CGFloat

    /// Radius of the two convex corners at the bottom.
    var bottomRadius: CGFloat

    init(topRadius: CGFloat = 6, bottomRadius: CGFloat = 14) {
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
    }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // Clamp so a large radius on a short/narrow rect degrades gracefully
        // instead of producing a self-intersecting path.
        let top = max(0, min(topRadius, rect.height / 2, rect.width / 4))
        let bottom = max(0, min(bottomRadius, rect.height - top, rect.width / 2 - top))

        // The vertical sides of the body sit `top` inset from the rect edges;
        // the concave corners flare outward from there to the full width.
        let leftEdge = rect.minX + top
        let rightEdge = rect.maxX - top

        var path = Path()

        // Start at the far top-left, flush with the screen edge.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Concave top-left: arc tucked into the corner at (leftEdge, minY),
        // turning the horizontal screen edge into the vertical body edge.
        path.addArc(
            tangent1End: CGPoint(x: leftEdge, y: rect.minY),
            tangent2End: CGPoint(x: leftEdge, y: rect.minY + top),
            radius: top
        )

        // Down the left side.
        path.addLine(to: CGPoint(x: leftEdge, y: rect.maxY - bottom))

        // Convex bottom-left.
        path.addArc(
            tangent1End: CGPoint(x: leftEdge, y: rect.maxY),
            tangent2End: CGPoint(x: leftEdge + bottom, y: rect.maxY),
            radius: bottom
        )

        // Across the bottom.
        path.addLine(to: CGPoint(x: rightEdge - bottom, y: rect.maxY))

        // Convex bottom-right.
        path.addArc(
            tangent1End: CGPoint(x: rightEdge, y: rect.maxY),
            tangent2End: CGPoint(x: rightEdge, y: rect.maxY - bottom),
            radius: bottom
        )

        // Up the right side.
        path.addLine(to: CGPoint(x: rightEdge, y: rect.minY + top))

        // Concave top-right, flaring back out to the screen edge.
        path.addArc(
            tangent1End: CGPoint(x: rightEdge, y: rect.minY),
            tangent2End: CGPoint(x: rect.maxX, y: rect.minY),
            radius: top
        )

        // The arc already terminates at (maxX, minY); closing traces the top
        // edge back along the screen boundary.
        path.closeSubpath()

        return path
    }
}

#Preview("Closed") {
    NotchShape(topRadius: 6, bottomRadius: 14)
        .fill(.black)
        .frame(width: 200, height: 32)
        .padding(40)
        .background(.gray)
}

#Preview("Open") {
    NotchShape(topRadius: 12, bottomRadius: 24)
        .fill(.black)
        .frame(width: 520, height: 180)
        .padding(40)
        .background(.gray)
}

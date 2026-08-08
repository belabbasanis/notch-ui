//
//  SVGPath.swift
//
//  Minimal SVG path parser, scoped precisely to what Grid Atlas emits.
//
//  `scripts/build-circuits.mjs` projects GeoJSON LineStrings into a 100x100
//  box and writes them as absolute moveto/lineto pairs terminated by a close:
//
//      M42.49 70.96L38.05 66.57L31.48 59.87 ... Z
//
//  No curves, no relative commands, no arcs. Rather than pull in a general SVG
//  library for a grammar of three commands, this parses exactly that subset and
//  refuses anything else loudly.
//

import SwiftUI

enum SVGPathError: Error, CustomStringConvertible {
    case unsupportedCommand(Character)
    case malformedCoordinate(String)
    case missingMoveTo

    var description: String {
        switch self {
        case .unsupportedCommand(let c):
            return """
                Unsupported path command '\(c)'. This parser handles only the \
                absolute M/L/Z subset that scripts/build-circuits.mjs emits. If \
                the generator has changed to emit curves, this parser needs to \
                grow to match.
                """
        case .malformedCoordinate(let s):
            return "Could not parse coordinate '\(s)'."
        case .missingMoveTo:
            return "Path does not begin with a moveto."
        }
    }
}

enum SVGPath {

    /// Parses absolute M/L/Z path data into a `Path` in the source coordinate
    /// space (here, 0...100 on both axes).
    static func parse(_ data: String) throws -> Path {
        var path = Path()
        var started = false

        // Split into command chunks: a letter followed by its coordinate text.
        var command: Character?
        var buffer = ""

        func flush() throws {
            guard let command else { return }
            defer { buffer = "" }

            switch command {
            case "M", "L":
                let numbers = try parseNumbers(buffer)
                guard numbers.count % 2 == 0, !numbers.isEmpty else {
                    throw SVGPathError.malformedCoordinate(buffer)
                }

                for index in stride(from: 0, to: numbers.count, by: 2) {
                    let point = CGPoint(x: numbers[index], y: numbers[index + 1])

                    // Per the SVG spec, coordinate pairs following an M beyond
                    // the first are implicit linetos.
                    if command == "M" && index == 0 {
                        path.move(to: point)
                        started = true
                    } else {
                        guard started else { throw SVGPathError.missingMoveTo }
                        path.addLine(to: point)
                    }
                }

            case "Z", "z":
                guard started else { throw SVGPathError.missingMoveTo }
                path.closeSubpath()

            default:
                throw SVGPathError.unsupportedCommand(command)
            }
        }

        for character in data {
            if character.isLetter {
                try flush()
                command = character
            } else {
                buffer.append(character)
            }
        }
        try flush()

        return path
    }

    /// Splits a run of coordinate text into numbers. Handles the compact form
    /// the generator uses, where a minus sign doubles as a separator
    /// (`10.5-3.2` is two numbers, not one).
    private static func parseNumbers(_ text: String) throws -> [CGFloat] {
        var numbers: [CGFloat] = []
        var current = ""

        func commit() throws {
            guard !current.isEmpty else { return }
            guard let value = Double(current) else {
                throw SVGPathError.malformedCoordinate(current)
            }
            numbers.append(CGFloat(value))
            current = ""
        }

        for character in text {
            switch character {
            case " ", ",", "\n", "\t":
                try commit()
            case "-" where !current.isEmpty && !current.hasSuffix("e") && !current.hasSuffix("E"):
                try commit()
                current = "-"
            default:
                current.append(character)
            }
        }
        try commit()

        return numbers
    }
}

/// A parsed circuit outline, scaled to fit whatever rect it is drawn into.
///
/// The source box is square (0 0 100 100) and each track's real aspect ratio is
/// already baked into its coordinates by the generator, so a uniform fit
/// preserves the true proportions. Do not scale the axes independently.
struct CircuitShape: Shape {
    let source: Path

    init(pathData: String) {
        // A malformed path is a build-time data problem, not a runtime state,
        // so fall back to an empty path and let the caller's preview show it
        // rather than crashing a menu bar app in the user's face.
        source = (try? SVGPath.parse(pathData)) ?? Path()
    }

    func path(in rect: CGRect) -> Path {
        let bounds = source.boundingRect
        guard bounds.width > 0, bounds.height > 0 else { return source }

        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        let width = bounds.width * scale
        let height = bounds.height * scale

        let transform = CGAffineTransform.identity
            .translatedBy(
                x: rect.minX + (rect.width - width) / 2,
                y: rect.minY + (rect.height - height) / 2
            )
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -bounds.minX, y: -bounds.minY)

        return source.applying(transform)
    }
}

import AppKit

/// The menu bar icon: the app icon's headphones and knotted scarf, as a one-colour template image
/// that macOS tints for the menu bar's appearance.
///
/// Drawn from the same coordinates as `Resources/AppIcon.icon` (a 1024-point canvas). The scarf is
/// separated from the headband by a thin transparent gap, since a template image has one colour.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: context, rect: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mufflr"
        return image
    }()

    /// The glyph's bounds on the 1024-point canvas, with room for the headband's round caps.
    private static let bounds = CGRect(x: 188, y: 186, width: 648, height: 617)
    private static let size = NSSize(width: 18, height: 18 * bounds.height / bounds.width)
    /// Width of the transparent gap around each scarf piece, in canvas points.
    private static let gap: CGFloat = 26

    static func draw(in context: CGContext, rect: CGRect) {
        let scale = rect.width / bounds.width
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        context.setFillColor(NSColor.black.cgColor)
        context.setStrokeColor(NSColor.black.cgColor)

        // Headphones.
        let headband = CGMutablePath()
        headband.move(to: CGPoint(x: 272, y: 579))
        headband.addLine(to: CGPoint(x: 272, y: 509))
        headband.addArc(
            center: CGPoint(x: 512, y: 509), radius: 240, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        headband.addLine(to: CGPoint(x: 752, y: 579))
        context.addPath(headband)
        context.setLineWidth(80)
        context.setLineCap(.round)
        context.strokePath()
        for x in [196.0, 660.0] {
            context.addPath(
                CGPath(
                    roundedRect: CGRect(x: x, y: 495, width: 168, height: 300), cornerWidth: 78, cornerHeight: 78,
                    transform: nil))
        }
        context.fillPath()

        // Scarf, back to front. Each piece first clears a gap around itself.
        for piece in [backTail, frontTail, knotAndFold] {
            context.saveGState()
            context.setBlendMode(.clear)
            context.addPath(piece)
            context.setLineWidth(gap * 2)
            context.setLineJoin(.round)
            context.strokePath()
            context.addPath(piece)
            context.fillPath()
            context.restoreGState()
            context.addPath(piece)
            context.fillPath()
        }
    }

    // MARK: Scarf pieces (from Resources/AppIcon.icon/Assets/scarf.svg and knot.svg)

    private static var backTail: CGPath {
        path(
            start: (554, 273),
            [
                .quad(526, 353, 389, 436), .quad(381, 441, 387, 450), .line(437, 525), .quad(442, 532, 451, 526),
                .quad(575, 454, 621, 306),
            ])
    }

    private static var frontTail: CGPath {
        path(
            start: (561, 284),
            [
                .quad(567, 441, 504, 577), .quad(500, 587, 511, 590), .quad(551, 602, 591, 608),
                .quad(603, 610, 607, 599),
                .quad(660, 440, 662, 303),
            ])
    }

    private static var fold: CGPath {
        path(
            start: (506, 229),
            [
                .quad(512, 193, 550, 197), .quad(593, 200, 630, 220), .line(600, 317), .quad(562, 311, 527, 314),
                .quad(488, 315, 497, 272),
            ])
    }

    /// The fold and the knot drawn as one piece, so no gap appears between them.
    private static var knotAndFold: CGPath {
        let path = CGMutablePath()
        path.addPath(fold)
        path.addPath(knot)
        return path
    }

    private static var knot: CGPath {
        path(
            start: (585, 219),
            [
                .quad(597, 190, 630, 201), .quad(671, 214, 703, 239), .quad(727, 256, 709, 286), .line(678, 335),
                .quad(662, 359, 636, 344), .quad(606, 326, 572, 314), .quad(546, 304, 555, 279),
            ])
    }

    private enum Segment {
        case line(CGFloat, CGFloat)
        case quad(CGFloat, CGFloat, CGFloat, CGFloat)
    }

    private static func path(start: (CGFloat, CGFloat), _ segments: [Segment]) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: start.0, y: start.1))
        for segment in segments {
            switch segment {
            case .line(let x, let y):
                path.addLine(to: CGPoint(x: x, y: y))
            case .quad(let cx, let cy, let x, let y):
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
            }
        }
        path.closeSubpath()
        return path
    }
}

import Foundation

/// Portable dimensions and coordinates; the drawing adapter owns the platform geometry.
public struct SeleneSize: Equatable, Sendable {
    public let width, height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct SelenePoint: Equatable, Sendable {
    public let x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Selene's 1920x1080 design canvas. Lengths are written in canvas units and
/// multiplied by `scale`, which follows the smaller window axis.
public struct SeleneCanvas: Equatable {
    public static let design = SeleneSize(width: 1920, height: 1080)

    public let size: SeleneSize
    /// The player's interface size: every unit grows, the window and the 16:9 stage do not.
    public let zoom: CGFloat

    public init(size: SeleneSize, zoom: CGFloat = 1) {
        self.size = SeleneSize(width: max(size.width, 0), height: max(size.height, 0))
        self.zoom = InterfaceZoom.clamped(zoom)
    }

    private var fit: Double {
        min(size.width / Self.design.width, size.height / Self.design.height)
    }

    public var scale: CGFloat { fit * zoom }

    /// The 16:9 stage, `design` scaled uniformly, centred inside `size`.
    public var stageSize: SeleneSize {
        SeleneSize(width: Self.design.width * fit, height: Self.design.height * fit)
    }

    public var stageOrigin: SelenePoint {
        let stage = stageSize
        return SelenePoint(x: (size.width - stage.width) / 2, y: (size.height - stage.height) / 2)
    }

    public func u(_ value: CGFloat) -> CGFloat {
        value * scale
    }

    /// The size a text is drawn at, in points. `larger` is the system's larger text, 1 when it is off.
    public func textPoints(_ units: CGFloat, larger: CGFloat = 1) -> CGFloat {
        larger == 1 ? u(units) : units * larger
    }

    /// The space added between the lines of a text of `units`, drawn at `points`.
    public static func lineSpacing(_ units: CGFloat, points: CGFloat) -> CGFloat {
        0
    }
}

/// The interface size the player chooses, in steps of 5 %.
public enum InterfaceZoom {
    public static let range: ClosedRange<CGFloat> = 0.8...1.25
    public static let step: CGFloat = 0.05

    public static func clamped(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 1 }
        return min(range.upperBound, max(range.lowerBound, (value / step).rounded() * step))
    }

    public static func stepped(_ value: CGFloat, by steps: Int) -> CGFloat {
        clamped(clamped(value) + CGFloat(steps) * step)
    }
}

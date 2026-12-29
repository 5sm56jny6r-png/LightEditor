import CoreGraphics
import Foundation

/// Straightening by a line: two points placed along something that should be level
/// (a horizon, a shelf) or upright (a lamp post, a wall's edge). The line levels to
/// whichever it's nearer, horizontal or vertical.
public enum LevelLine {
    public enum Orientation: Sendable, Equatable {
        case horizontal, vertical

        public var displayName: String {
            switch self {
            case .horizontal: "level"
            case .vertical: "upright"
            }
        }
    }

    /// The shortest line that counts, in the points' units; shorter is likely a slip.
    public static let minimumLength: CGFloat = 12

    /// The change to the straighten angle (degrees, counter-clockwise positive, the
    /// recipe's convention) that makes the line from `a` to `b` level or upright.
    ///
    /// The points are on the photo as shown, in a space with y pointing down and the
    /// same unit both ways (view points, or pixels), so the line's angle on screen is
    /// its angle in the photo. The photo is shown already straightened, so the change
    /// adds to the current angle.
    public static func correction(from a: CGPoint, to b: CGPoint) -> (degrees: Double, orientation: Orientation)? {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        guard (dx * dx + dy * dy).squareRoot() >= Double(minimumLength) else { return nil }
        // Counter-clockwise from the x axis with y up, then folded to -90...90: a line
        // has no direction.
        var angle = atan2(-dy, dx) * 180 / .pi
        if angle > 90 { angle -= 180 } else if angle <= -90 { angle += 180 }
        if abs(angle) <= 45 { return (-angle, .horizontal) }
        let tilt = angle > 0 ? angle - 90 : angle + 90
        return (-tilt, .vertical)
    }

    /// The new straighten angle for `geometry` once the line is level: kept within the
    /// slider's ±45° and to its 0.1° steps. Auto straighten is turned off, since the line
    /// now says where level is.
    public static func leveling(_ geometry: CropGeometry, by degrees: Double) -> CropGeometry {
        var leveled = geometry
        leveled.angle = (min(max(geometry.angle + degrees, -45), 45) * 10).rounded() / 10
        leveled.auto = nil
        return leveled
    }
}

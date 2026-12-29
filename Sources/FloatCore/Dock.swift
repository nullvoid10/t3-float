import CoreGraphics

public enum Side: String, Sendable { case left, right }

/// Where the widget sits: a side of the screen, and how far up its top edge is.
public struct Dock: Equatable, Sendable {
    public var side: Side
    /// Top edge of the widget, 0 at the bottom of the usable screen and 1 at the top.
    public var top: Double

    public init(side: Side, top: Double) {
        self.side = side
        self.top = top
    }

    public static let bottomRight = Dock(side: .right, top: 0.2)

    /// The side nearest to where a dragged widget was let go.
    public init(droppedAt frame: CGRect, in area: CGRect) {
        side = frame.midX < area.midX ? .left : .right
        top = area.height > 0 ? min(1, max(0, (frame.maxY - area.minY) / area.height)) : 0
    }

    /// Flush with the side, and always fully on screen however tall it gets.
    public func frame(size: CGSize, in area: CGRect) -> CGRect {
        let x = side == .left ? area.minX : area.maxX - size.width
        let wanted = area.minY + area.height * top - size.height
        let y = max(area.minY, min(wanted, area.maxY - size.height))
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}

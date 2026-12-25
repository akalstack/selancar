import CoreGraphics

/// How a button sits in the corner of a rounded surface: the same gap on both sides, and a radius that follows
/// the corner. Every such button takes its place and its radius from here.
public enum Corner {
    /// Of the sheet that the toolbar and the page lie on.
    public static let sheet: CGFloat = 14
    /// Between two toolbar buttons.
    public static let gap: CGFloat = 4
    /// Between the edge of a sheet and a button in its corner.
    public static let edge: CGFloat = 6
    /// Between the edge of the page's place and a button in its corner.
    public static let pageGap: CGFloat = 8

    public static func radius(in surface: CGFloat, gap: CGFloat = edge) -> CGFloat { max(0, surface - gap) }

    /// Of a surface around a round button in its corner: both curves run beside each other.
    public static func radius(around button: CGFloat, gap: CGFloat) -> CGFloat { button / 2 + gap }

    /// The gap that centers a button in a row, so it can have the same one at the end of the row.
    public static func gap(of button: CGFloat, in row: CGFloat) -> CGFloat { (row - button) / 2 }

    public static func topRight(of surface: CGRect, size: CGFloat, gap: CGFloat = edge) -> CGRect {
        CGRect(x: surface.maxX - gap - size, y: surface.minY + gap, width: size, height: size)
    }
}

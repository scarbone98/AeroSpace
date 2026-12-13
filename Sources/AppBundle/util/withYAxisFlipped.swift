import Foundation

extension CGRect {
    /// Convert AppKit's bottom-left origin to AX's top-left origin on the main screen.
    func withYAxisFlipped(mainMonitorHeight: CGFloat) -> Rect {
        let rect = toRect()
        return rect.with(\.topLeftY, mainMonitorHeight - rect.topLeftY)
    }
}

extension Point {
    var withYAxisFlipped: Point {
        consuming get {
            self.y = mainMonitorInfo.height - self.y
            return self
        }
    }
}

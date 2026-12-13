import AppKit
import Common

private struct MonitorInfoImpl {
    let monitorAppKitNsScreenScreensId: Int
    let name: String
    let rect: Rect
    let visibleRect: Rect
    let isMain: Bool
}

extension MonitorInfoImpl: MonitorInfo {
    var height: CGFloat { rect.height }
    var width: CGFloat { rect.width }
}

/// Use it instead of NSScreen because it can be mocked in tests
protocol MonitorInfo: AeroAny {
    /// The index in NSScreen.screens array. 1-based index
    var monitorAppKitNsScreenScreensId: Int { get }
    var name: String { get }
    var rect: Rect { get }
    var visibleRect: Rect { get }
    var width: CGFloat { get }
    var height: CGFloat { get }
    var isMain: Bool { get }
}

final class LazyMonitorInfo: MonitorInfo {
    private let screen: NSScreen
    let monitorAppKitNsScreenScreensId: Int
    var name: String { screen.localizedName }
    let width: CGFloat
    let height: CGFloat
    let isMain: Bool
    private var _rect: Rect?
    private var _visibleRect: Rect?

    init(monitorAppKitNsScreenScreensId: Int, isMain: Bool, _ screen: NSScreen) {
        self.monitorAppKitNsScreenScreensId = monitorAppKitNsScreenScreensId
        self.width = screen.frame.width // Don't call rect because it would cause recursion during mainMonitor init
        self.height = screen.frame.height // Don't call rect because it would cause recursion during mainMonitor init
        self.screen = screen
        self.isMain = isMain
    }

    var rect: Rect {
        _rect ?? screen.frame.withYAxisFlipped(mainMonitorHeight: height).also { _rect = $0 }
    }

    var visibleRect: Rect {
        _visibleRect ?? screen.visibleFrame.withYAxisFlipped(mainMonitorHeight: height).also { _visibleRect = $0 }
    }
}

// Note to myself: Don't use NSScreen.main, it's garbage
// 1. The name is misleading, it's supposed to be called "focusedScreen"
// 2. It's inaccurate because NSScreen.main doesn't work correctly from NSWorkspace.didActivateApplicationNotification &
//    kAXFocusedWindowChangedNotification callbacks.
extension NSScreen {
    fileprivate func toMonitorInfo(monitorAppKitNsScreenScreensId: Int, mainMonitorHeight: CGFloat) -> MonitorInfo {
        MonitorInfoImpl(
            monitorAppKitNsScreenScreensId: monitorAppKitNsScreenScreensId,
            name: localizedName,
            rect: frame.withYAxisFlipped(mainMonitorHeight: mainMonitorHeight),
            visibleRect: visibleFrame.withYAxisFlipped(mainMonitorHeight: mainMonitorHeight),
            isMain: isMainScreen,
        )
    }

    fileprivate var isMainScreen: Bool {
        frame.minX == 0 && frame.minY == 0
    }
}

private let testMonitorInfoRect = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
private let testMonitorInfo = MonitorInfoImpl(
    monitorAppKitNsScreenScreensId: 1,
    name: "Test Monitor",
    rect: testMonitorInfoRect,
    visibleRect: testMonitorInfoRect,
    isMain: true,
)

var mainMonitorInfo: MonitorInfo {
    if isUnitTest { return testMonitorInfo }
    guard let screen = mainScreen(in: NSScreen.screens) else { return testMonitorInfo }
    return LazyMonitorInfo(monitorAppKitNsScreenScreensId: screen.index + 1, isMain: true, screen.value)
}

private func mainScreen(in screens: [NSScreen]) -> (index: Int, value: NSScreen)? {
    // The main screen may be unavailable during display reconfiguration.
    screens.withIndex.singleOrNil(where: \.value.isMainScreen) ?? screens.first.map { (0, $0) }
}

var globalUnsortedMonitorInfos: [MonitorInfo] {
    if isUnitTest { return [testMonitorInfo] }
    let screens = NSScreen.screens
    guard let mainHeight = mainScreen(in: screens)?.value.frame.height else { return [] }
    return screens.enumerated().map {
        $0.element.toMonitorInfo(monitorAppKitNsScreenScreensId: $0.offset + 1, mainMonitorHeight: mainHeight)
    }
}

var globalSortedMonitorInfos: [MonitorInfo] {
    globalUnsortedMonitorInfos.sortedBy([\.rect.minX, \.rect.minY])
}

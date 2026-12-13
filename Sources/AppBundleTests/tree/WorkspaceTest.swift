@testable import AppBundle
import Combine
import Foundation
import Testing

@MainActor
@Suite(.serializedGlobally)
struct WorkspaceTest {
    init() { setUpWorkspacesForTests() }

    @Test func testGarbageCollectedWorkspaceIsUnbound() {
        let garbage = Workspace.get(byName: "a")
        Workspace.garbageCollectUnusedWorkspaces()
        #expect(garbage.parent == nil)
        #expect(Workspace.get(byName: "a") !== garbage)
    }

    @Test func testGarbageCollectAndForceAssignDontDuplicateWorkspaces() {
        config.workspaceToMonitorForceAssignment = ["a": [.main]]
        for _ in 1 ... 3 {
            Workspace.garbageCollectUnusedWorkspaces()
            Workspace.forceAssignWorkspaces()
        }
        let container = mainMonitorInfo.toMonitorOrRearrangeMonitors().getWorkspacesContainerOrCreate()
        #expect(container.children.filterIsInstance(of: Workspace.self).count { $0.name == "a" } == 1)
    }

    @Test func testUpdateTrayTextAfterGarbageCollection() {
        _ = Workspace.get(byName: "a")
        Workspace.garbageCollectUnusedWorkspaces()
        #expect(Workspace.get(byName: "a").focusWorkspace())
        updateTrayText()
        #expect(mainMonitorInfo.visibleWorkspace === globalFocus.workspace)
    }

    @Test func testSingleMonitorFloatingLayout() async throws {
        let ws = globalFocus.workspace
        let window = TestWindow.new(id: 1, parent: ws.floatingWindowsContainer)
        window.lastAppliedLayoutPhysicalRect = mainMonitorInfo.rect
        window.lastAppliedLayoutVirtualRect = mainMonitorInfo.rect
        try await ws.layoutWorkspace(isOnlyVisibleWorkspace: true)
        #expect(window.frameReadCount == 0)
        #expect(window.frameWrites.isEmpty)
        #expect(window.lastAppliedLayoutPhysicalRect == nil)
        #expect(window.lastAppliedLayoutVirtualRect == nil)

        window.isFullscreen = true
        try await ws.layoutWorkspace(isOnlyVisibleWorkspace: true)
        #expect(window.frameReadCount == 0)
        #expect(window.frameWrites.count == 1)
        #expect(window.frameWrites.first?.1 == mainMonitorInfo.visibleRectPaddedByOuterGaps.size)
        #expect(!window.isFullscreen)

        try await ws.layoutWorkspace(isOnlyVisibleWorkspace: false)
        #expect(window.frameReadCount == 1)
    }

    @Test func testTrayPublishesOnlyChanges() {
        let model = TrayMenuModel.shared
        let ws = globalFocus.workspace
        let window = TestWindow.new(id: 1, parent: ws.rootTilingContainer)
        updateTrayText()
        var changes = 0
        let subscription = model.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }
        updateTrayText()
        #expect(changes == 0)
        window.isFullscreen = true
        updateTrayText()
        #expect(changes > 0)
        #expect(model.trayText.contains("[\(ws.name)]"))
        #expect(model.trayItems.contains { $0.name == ws.name && $0.hasFullscreenWindows })
        #expect(model.workspaces.contains { $0.name == ws.name && $0.hasFullscreenWindows })
    }

    @Test func testSecondaryDisplayCoordinatesUseMainHeight() {
        let rect = CGRect(x: -1200, y: 200, width: 1200, height: 1600).withYAxisFlipped(mainMonitorHeight: 1080)
        #expect(rect.topLeftX == -1200)
        #expect(rect.topLeftY == -720)
        #expect(rect.size == CGSize(width: 1200, height: 1600))
    }
}

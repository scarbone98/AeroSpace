@testable import AppBundle
import Common
import CoreGraphics
import Testing

@Suite
struct AxFrameCacheTest {
    @Test func testSkipWhenFrameUnchanged() {
        let pos = Point(x: 8, y: 48)
        let size = CGSize(width: 1200, height: 1380)
        assertEquals(
            planFrameWrite(prevTopLeft: pos, prevSize: size, topLeft: Point(x: 8.2, y: 48.1), size: CGSize(width: 1200.3, height: 1379.8)),
            .skip,
        )
    }

    @Test func testSizeOnlyWhenTopLeftUnchanged() {
        let pos = Point(x: 8, y: 48)
        let oldSize = CGSize(width: 1200, height: 1380)
        let newSize = CGSize(width: 1320, height: 1380)
        assertEquals(
            planFrameWrite(prevTopLeft: pos, prevSize: oldSize, topLeft: pos, size: newSize),
            .sizeOnly(newSize),
        )
    }

    @Test func testPosOnlyWhenSizeUnchangedOrNil() {
        let oldPos = Point(x: 8, y: 48)
        let newPos = Point(x: 2559, y: 1439)
        let size = CGSize(width: 1200, height: 1380)
        assertEquals(
            planFrameWrite(prevTopLeft: oldPos, prevSize: size, topLeft: newPos, size: nil),
            .posOnly(newPos),
        )
        assertEquals(
            planFrameWrite(prevTopLeft: oldPos, prevSize: size, topLeft: newPos, size: size),
            .posOnly(newPos),
        )
    }

    @Test func testSameMonitorShrinkUsesSizeThenPos() {
        let oldPos = Point(x: 8, y: 48)
        let oldSize = CGSize(width: 2544, height: 1380)
        let newPos = Point(x: 1284, y: 48)
        let newSize = CGSize(width: 1268, height: 1380)
        assertEquals(
            planFrameWrite(prevTopLeft: oldPos, prevSize: oldSize, topLeft: newPos, size: newSize),
            .sizeThenPos(newSize, newPos),
        )
    }

    @Test func testSameMonitorGrowUsesPosThenSize() {
        let oldPos = Point(x: 1284, y: 48)
        let oldSize = CGSize(width: 1268, height: 1380)
        let newPos = Point(x: 1164, y: 48)
        let newSize = CGSize(width: 1388, height: 1380)
        assertEquals(
            planFrameWrite(prevTopLeft: oldPos, prevSize: oldSize, topLeft: newPos, size: newSize),
            .posThenSize(newPos, newSize),
        )
    }

    @Test func testFirstPlacementAndCrossMonitorUseFullThreeStep() {
        let pos = Point(x: 8, y: 48)
        let size = CGSize(width: 1200, height: 1380)
        assertEquals(
            planFrameWrite(prevTopLeft: nil, prevSize: nil, topLeft: pos, size: size),
            .sizePosSize(size, pos),
        )
        // Cross-monitor jump (> 3000pt away)
        let farPos = Point(x: -1072, y: -1032)
        let farSize = CGSize(width: 1064, height: 1864)
        assertEquals(
            planFrameWrite(prevTopLeft: pos, prevSize: size, topLeft: farPos, size: farSize),
            .sizePosSize(farSize, farPos),
        )
    }

    @Test func testSelfEchoSuppressionAndInvalidation() {
        let cache = AxThreadFrameCache()
        assertFalse(cache.isRecentSelfSet(42, within: 0.35))
        assertFalse(cache.consumeInvalidation(42))

        cache.recordSelfSet(42)
        assertTrue(cache.isRecentSelfSet(42, within: 0.35))
        assertFalse(cache.isRecentSelfSet(42, within: 0.0))

        cache.invalidate(42)
        assertTrue(cache.consumeInvalidation(42))
        assertFalse(cache.consumeInvalidation(42))

        cache.invalidate(42)
        cache.recordSelfSet(42)
        assertFalse(cache.consumeInvalidation(42))

        assertFalse(cache.isEuiCachedFalse())
        cache.cacheEuiFalse(for: 5.0)
        assertTrue(cache.isEuiCachedFalse())
        cache.cacheEuiFalse(for: 0.0)
        assertFalse(cache.isEuiCachedFalse())
    }
}

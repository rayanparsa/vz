// OverlaySizeTests.swift
//
// The size of an overlay disk: an explicit size is strict, the default only grows.

import Testing

@testable import LabCore

@Suite struct OverlaySizeTests {
    // Block counts: a 3-block base, a 20-block default.
    let base = 3
    let defaultBlocks = 20

    @Test func defaultIsTenGibibytes() {
        #expect(Disk.defaultOverlaySize == ByteSize(parsing: "10GiB"))
    }

    @Test func newOverlayWithoutSizeGetsTheDefault() {
        #expect(Disk.overlaySize(requested: nil, base: base, current: nil, defaultBlocks: defaultBlocks) == .blocks(20))
    }

    @Test func baseLargerThanTheDefaultKeepsItsSize() {
        #expect(Disk.overlaySize(requested: nil, base: 30, current: nil, defaultBlocks: defaultBlocks) == .blocks(30))
    }

    @Test func overlayFromBeforeTheDefaultGrows() {
        // An overlay made at the base size, before overlays had a default.
        #expect(Disk.overlaySize(requested: nil, base: base, current: 3, defaultBlocks: defaultBlocks) == .blocks(20))
    }

    @Test func removingSizeNeverShrinks() {
        #expect(Disk.overlaySize(requested: nil, base: base, current: 40, defaultBlocks: defaultBlocks) == .blocks(40))
    }

    @Test func readOnlyOverlayKeepsItsSize() {
        #expect(
            Disk.overlaySize(requested: nil, base: base, current: 3, defaultBlocks: defaultBlocks, canGrow: false)
                == .blocks(3)
        )
    }

    @Test func explicitSizeWins() {
        #expect(Disk.overlaySize(requested: 8, base: base, current: nil, defaultBlocks: defaultBlocks) == .blocks(8))
        #expect(Disk.overlaySize(requested: 50, base: base, current: 20, defaultBlocks: defaultBlocks) == .blocks(50))
    }

    @Test func explicitSizeBelowTheBaseIsAnError() {
        #expect(
            Disk.overlaySize(requested: 2, base: base, current: nil, defaultBlocks: defaultBlocks) == .smallerThanBase
        )
    }

    @Test func explicitSizeNeverShrinks() {
        #expect(
            Disk.overlaySize(requested: 10, base: base, current: 20, defaultBlocks: defaultBlocks)
                == .wouldShrink(current: 20)
        )
    }
}

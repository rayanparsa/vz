// OverlaySize.swift
//
// How big an overlay disk is. The guest sees `size` from the lab file, or a
// default roomy enough to install software: a cloud image is only a few GiB,
// so an overlay of that size is full after the first package install. The
// extra space is copy-on-write, so it costs nothing on the Mac until the
// guest writes to it, and cloud-init grows the guest's filesystem into it.

extension Disk {
    /// The size of an overlay disk without `size`, unless its base image is larger.
    public static let defaultOverlaySize = ByteSize.gibibytes(10)

    /// The block count an overlay should have, or why it cannot have one.
    public enum OverlaySize: Equatable, Sendable {
        /// The overlay should have this many blocks: create it so, or grow it to it.
        case blocks(Int)
        /// An explicit `size` below the base image.
        case smallerThanBase
        /// An explicit `size` below the overlay that exists: disks never shrink.
        case wouldShrink(current: Int)
    }

    /// Sizes in blocks of the disk's block size.
    /// - Parameters:
    ///   - requested: `size` from the lab file, if any.
    ///   - base: the base image.
    ///   - current: the overlay on disk, if it exists.
    ///   - defaultBlocks: `defaultOverlaySize`.
    ///   - canGrow: false for a read-only overlay, which keeps the size it has.
    ///
    /// An explicit size is strict. The default only ever grows a disk, so removing
    /// `size` from a lab file never fails or shrinks an overlay that was made larger.
    public static func overlaySize(
        requested: Int?,
        base: Int,
        current: Int?,
        defaultBlocks: Int,
        canGrow: Bool = true
    ) -> OverlaySize {
        guard let requested else {
            if let current, !canGrow { return .blocks(current) }
            return .blocks(max(base, defaultBlocks, current ?? 0))
        }
        if requested < base { return .smallerThanBase }
        if let current, requested < current { return .wouldShrink(current: current) }
        return .blocks(requested)
    }
}

// Composition.swift
//
// The composition root: the one place that knows the concrete platforms,
// image makers and services. Commands get what they need from here; the
// layers below never build their own collaborators.

import Foundation
import LabCore
import LabImages
import LabOS
import LabRuntime

enum Composition {
    /// Every catalog image vz can pull.
    static let images = ImageCatalog(StandardImages.all)

    /// Every machine type a node can name with `platform:`.
    static let platforms = PlatformTable(StandardPlatforms.all)

    /// Fetches into `images` (default ~/.vz/images), caching in ~/.vz/cache.
    static func fetcher(images: URL = DataHome.images) -> ImageFetcher {
        ImageFetcher(imagesDirectory: images, cacheDirectory: DataHome.cache, network: URLSessionDownloading())
    }

    /// The lab file's own rules, where the lab keeps its files, then each
    /// node's platform rules and host limits.
    static func validate(_ loaded: LoadedLab) -> [ValidationIssue] {
        Validator().validate(loaded.lab, host: HostCapabilities(nestedVirtualization: HostFacts.nestedVirtualization))
            + LabFolderRules.issues(for: loaded)
            + platforms.validate(loaded)
    }

    /// The planner the engine uses: each node's platform, looked up by name.
    static func planner() -> PlatformTable {
        platforms
    }
}

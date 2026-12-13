import Foundation
import Darwin
import UIKit

// MARK: - Models

struct InstalledApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let containerPath: String
    let version: String
    let icon: UIImage?

    var id: String { bundleID }
    var displayName: String {
        AppDisplayNamePolicy.resolve(bundleID: bundleID, candidates: [name])
    }

    static func == (lhs: InstalledApp, rhs: InstalledApp) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct FileEntry: Identifiable, Hashable {
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modifiedAt: Date?
    let childCount: Int?

    var id: String { path }
    var sizeText: String {
        guard size >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    init(
        name: String,
        path: String,
        isDirectory: Bool,
        size: Int64,
        modifiedAt: Date? = nil,
        childCount: Int? = nil
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modifiedAt = modifiedAt
        self.childCount = childCount
    }

    func withDirectorySummary(_ summary: FileBrowserDirectorySummary?) -> FileEntry {
        FileEntry(
            name: name,
            path: path,
            isDirectory: isDirectory,
            size: summary.map { $0.isPartial ? Int64(-2) : $0.byteCount } ?? Int64(-2),
            modifiedAt: modifiedAt,
            childCount: summary?.childCount
        )
    }
}

// MARK: - Store

enum ContainerStore {
    private struct ContainerIndexEntry {
        let createdAt: Date
        let paths: [String: String]
    }

    private static var containerIndexCache: [String: ContainerIndexEntry] = [:]
    private static let containerIndexLock = NSLock()
    private static let containerIndexTTL: TimeInterval = 3

    static let appDataRoot = "/private/var/mobile/Containers/Data/Application"
    private static let rememberedContainersKey = "SASUKE.rememberedContainers"
    static let appGroupRoot = "/private/var/mobile/Containers/Shared/AppGroup"
    static let systemGroupRoot = "/private/var/mobile/Containers/Shared/SystemGroup"
    static let systemDataRoot = "/private/var/mobile/Containers/Data/System"
    private static let applicationBundleRoots: [(path: String, nested: Bool)] = [
        ("/var/containers/Bundle/Application", true),
        ("/Applications", false),
        ("/System/Applications", false)
    ]
    /// Resolves an app data container, App Group or System Group from the
    /// container metadata plists. Requires the hotd0g sandbox escape.
    static func resolveContainerPath(bundleID: String) -> String? {
        if bundleID.hasPrefix("systemgroup.") {
            return resolveSystemGroupContainerPath(bundleID: bundleID)
        }
        if bundleID.hasPrefix("group.") {
            return resolveAppGroupContainerPath(bundleID: bundleID)
        }
        return resolveAppContainerPath(bundleID: bundleID)
    }

    static func resolveAppGroupContainerPath(bundleID: String) -> String? {
        guard (try? PatchPathValidator.canonicalBundleIdentifier(bundleID)) == bundleID else {
            return nil
        }
        guard let path = newestContainerPath(in: appGroupRoot, matching: bundleID),
              isAppGroupContainerPath(path) else {
            log("patch: metadata scan could not resolve group \(bundleID)")
            return nil
        }
        log("patch: metadata scan resolved group \(bundleID)")
        return path
    }

    static func resolveSystemGroupContainerPath(bundleID: String) -> String? {
        guard (try? PatchPathValidator.canonicalBundleIdentifier(bundleID)) == bundleID else {
            return nil
        }
        for root in [systemGroupRoot, systemDataRoot] {
            if let path = newestContainerPath(in: root, matching: bundleID),
               isSystemGroupContainerPath(path) {
                log("patch: metadata scan resolved system group \(bundleID)")
                return path
            }
        }
        log("patch: metadata scan could not resolve system group \(bundleID)")
        return nil
    }

    static func isSystemGroupContainerPath(_ path: String) -> Bool {
        let canonicalPath = ContainerDiscoveryMerger.canonicalPath(path)
        let roots = [systemGroupRoot, systemDataRoot].map {
            ContainerDiscoveryMerger.canonicalPath($0)
        }
        guard roots.contains(where: { canonicalPath.hasPrefix($0 + "/") }) else {
            return false
        }
        return UUID(uuidString: (canonicalPath as NSString).lastPathComponent) != nil
    }

    static func isAppGroupContainerPath(_ path: String) -> Bool {
        let canonicalRoot = ContainerDiscoveryMerger.canonicalPath(appGroupRoot)
        let canonicalPath = ContainerDiscoveryMerger.canonicalPath(path)
        guard canonicalPath.hasPrefix(canonicalRoot + "/") else { return false }
        return UUID(uuidString: (canonicalPath as NSString).lastPathComponent) != nil
    }

    static func isContainerPath(_ path: String) -> Bool {
        isApplicationContainerPath(path)
            || isAppGroupContainerPath(path)
            || isSystemGroupContainerPath(path)
    }

    static func resolveAppContainerPath(bundleID: String, allowDeepScan: Bool = true) -> String? {
        guard (try? PatchPathValidator.canonicalBundleIdentifier(bundleID)) == bundleID else {
            return nil
        }
        log("patch: resolving \(bundleID)")

        // A direct PhotosFileProvider grant can be the only usable access when
        // the root token does not cover children. The browser already relies on
        // this path, so patch apply must use it too or it reports app_unavailable
        // even though the same container opens fine in Files.
        if let recovered = SandboxEscape.recoveredPath(forBundleID: bundleID),
           isApplicationContainerPath(recovered) {
            log("patch: direct grant resolved \(bundleID)")
            return recovered
        }

        // LSApplicationProxy exposes the live data-container URL without
        // reading the container metadata plist. On builds where the metadata
        // scan cannot read the root, this keeps Apply working for an app the
        // browser can already list through LaunchServices.
        if let raw = launchServicesContainerPath(bundleID: bundleID),
           let path = usableAppContainerPath(raw, bundleID: bundleID, source: "LaunchServices") {
            return path
        }

        // The single-proxy selector can fail while the allApplications
        // enumeration used by the app list still returns the container. This
        // is the same data source the browser shows.
        if allowDeepScan,
           let raw = installedAppContainerPath(bundleID: bundleID),
           let path = usableAppContainerPath(raw, bundleID: bundleID, source: "installed-app scan") {
            return path
        }

        if let scanned = resolveAppContainerPathByMetadataScan(bundleID: bundleID) {
            log("patch: metadata scan resolved \(bundleID)")
            return scanned
        }

        // The browser can infer a container from preferences or snapshot
        // evidence even when LaunchServices returns no app table. Remember
        // that verified path so Apply does not have to repeat the whole scan.
        // Keep it below the live sources so a reinstall cannot leave a stale
        // remembered path in front of the new container.
        if allowDeepScan,
           let remembered = rememberedAppContainerPath(bundleID: bundleID) {
            return remembered
        }

        if allowDeepScan,
           let preference = resolveAppContainerPathByPreferenceProbe(bundleID: bundleID) {
            return preference
        }

        // Last resort when the metadata plist itself is unreadable: identify
        // the container from the same saved-state/preferences/artifact
        // evidence the browser uses, and pick the newest container that
        // resolves to this exact bundle ID.
        if allowDeepScan,
           let content = resolveAppContainerPathByContentScan(bundleID: bundleID) {
            return content
        }
        log("patch: \(bundleID) unresolved; detail=\(SandboxEscape.lastErrorDetail())")
        return nil
    }

    private static func resolveAppContainerPathByContentScan(bundleID: String) -> String? {
        let directories = enumerateDirectories(path: appDataRoot)
        guard !directories.isEmpty else { return nil }
        let rawInfo = installedAppInfo() as? [String: [String: Any]] ?? [:]
        let launchServicesIdentifiers = Set(launchServicesStoreIdentifiers())
        // Do not gate this scan on the allApplications table or the
        // LaunchServices cache: both can be empty on iOS 27 even when the
        // browser has already identified the container from preferences,
        // saved state or snapshot artifacts. The per-container evidence below
        // still has to resolve to this exact bundle ID.
        log("patch: content scan started \(bundleID)")

        var knownAppsByBundleID: [String: InstalledApp] = [:]
        for (identifier, info) in rawInfo {
            guard let path = info["container"] as? String, !path.isEmpty else { continue }
            knownAppsByBundleID[identifier] = InstalledApp(
                bundleID: identifier,
                name: info["name"] as? String ?? identifier,
                containerPath: path,
                version: info["version"] as? String ?? "",
                icon: info["icon"] as? UIImage
            )
        }

        let ownContainer = ContainerDiscoveryMerger.canonicalPath(NSHomeDirectory())
        var best: (path: String, date: Date)?
        for directory in directories {
            guard UUID(uuidString: (directory as NSString).lastPathComponent) != nil,
                  isApplicationContainerPath(directory),
                  ContainerDiscoveryMerger.canonicalPath(directory) != ownContainer else {
                continue
            }
            if let metadata = readContainerMetadata(containerPath: directory),
               !metadata.bundleID.isEmpty {
                guard metadata.bundleID == bundleID else { continue }
                let attributes = try? FileManager.default.attributesOfItem(atPath: directory)
                let modified = attributes?[.modificationDate] as? Date ?? .distantPast
                if best == nil || modified > best!.date {
                    best = (path: directory, date: modified)
                }
                continue
            }
            let fallback = InstalledApp(
                bundleID: (directory as NSString).lastPathComponent,
                name: "",
                containerPath: directory,
                version: "",
                icon: nil
            )
            guard let inferred = inferredApp(
                for: fallback,
                knownAppsByBundleID: knownAppsByBundleID,
                launchServicesIdentifiers: launchServicesIdentifiers,
                logUnresolved: false
            ), inferred.bundleID == bundleID else {
                continue
            }
            let attributes = try? FileManager.default.attributesOfItem(atPath: directory)
            let modified = attributes?[.modificationDate] as? Date ?? .distantPast
            if best == nil || modified > best!.date {
                best = (path: directory, date: modified)
            }
        }
        if let best {
            if !SandboxEscape.grantContainer(best.path) {
                log("patch: content scan grant failed for \(best.path)")
            }
            log("patch: content scan resolved \(bundleID) -> \(best.path)")
            rememberAppContainer(bundleID: bundleID, path: best.path)
            return best.path
        }
        return nil
    }

    // MARK: Remembered / preference resolution

    static func rememberAppContainer(bundleID: String, path: String) {
        let canonical = ContainerDiscoveryMerger.canonicalPath(path)
        guard isApplicationContainerPath(canonical) else { return }
        var map = (UserDefaults.standard.dictionary(forKey: rememberedContainersKey) as? [String: String]) ?? [:]
        guard map[bundleID] != canonical else { return }
        map[bundleID] = canonical
        UserDefaults.standard.set(map, forKey: rememberedContainersKey)
        log("patch: remembered \(bundleID) -> \(canonical)")
    }

    private static func forgetAppContainer(bundleID: String) {
        var map = (UserDefaults.standard.dictionary(forKey: rememberedContainersKey) as? [String: String]) ?? [:]
        guard map.removeValue(forKey: bundleID) != nil else { return }
        UserDefaults.standard.set(map, forKey: rememberedContainersKey)
    }

    static func rememberedAppContainerPath(bundleID: String) -> String? {
        guard let map = UserDefaults.standard.dictionary(forKey: rememberedContainersKey) as? [String: String],
              let raw = map[bundleID] else {
            return nil
        }
        let path = ContainerDiscoveryMerger.canonicalPath(raw)
        guard isApplicationContainerPath(path) else {
            log("patch: remembered path for \(bundleID) is not an app container; dropping it")
            forgetAppContainer(bundleID: bundleID)
            return nil
        }
        // Request the per-container grant before probing existence: outside
        // the app sandbox lstat fails even for a container that is present.
        let granted = SandboxEscape.grantContainer(path)
        let exists = FileManager.default.fileExists(atPath: path)
        guard exists || ContainerStore.containerPathIsUsable(path) else {
            log("patch: remembered container for \(bundleID) is not readable yet: \(path)")
            return nil
        }
        if let metadata = readContainerMetadata(containerPath: path),
           !metadata.bundleID.isEmpty,
           metadata.bundleID != bundleID {
            log("patch: remembered container for \(bundleID) is now \(metadata.bundleID); dropping it")
            forgetAppContainer(bundleID: bundleID)
            return nil
        }
        if !granted {
            log("patch: remembered container grant failed for \(bundleID); using readable path anyway")
        }
        log("patch: remembered container resolved \(bundleID) -> \(path)")
        return path
    }

    private static func resolveAppContainerPathByPreferenceProbe(bundleID: String) -> String? {
        let directories = enumerateDirectories(path: appDataRoot)
        guard !directories.isEmpty else { return nil }
        let ownContainer = ContainerDiscoveryMerger.canonicalPath(NSHomeDirectory())
        let preferenceName = bundleID + ".plist"
        let savedStateName = bundleID + ".savedState"
        var best: (path: String, date: Date)?

        for directory in directories {
            guard UUID(uuidString: (directory as NSString).lastPathComponent) != nil,
                  isApplicationContainerPath(directory),
                  ContainerDiscoveryMerger.canonicalPath(directory) != ownContainer else {
                continue
            }
            let library = (directory as NSString).appendingPathComponent("Library")
            let preferencesDirectory = (library as NSString)
                .appendingPathComponent("Preferences")
            let savedStateDirectory = (library as NSString)
                .appendingPathComponent("Saved Application State")
            let preferencePath = (preferencesDirectory as NSString)
                .appendingPathComponent(preferenceName)
            let savedStatePath = (savedStateDirectory as NSString)
                .appendingPathComponent(savedStateName)
            var matched = FileManager.default.fileExists(atPath: preferencePath)
                || FileManager.default.fileExists(atPath: savedStatePath)
            if !matched {
                // lstat can fail on an unreadable parent even when the
                // directory itself is listable through the escape.
                let preferenceNames = (try? FileManager.default.contentsOfDirectory(
                    atPath: preferencesDirectory
                )) ?? []
                let savedStateNames = (try? FileManager.default.contentsOfDirectory(
                    atPath: savedStateDirectory
                )) ?? []
                matched = preferenceNames.contains(preferenceName)
                    || savedStateNames.contains(savedStateName)
            }
            if !matched, bundleID == "com.garena.ffvn" {
                // Free Fire VN stores its downloaded assets here even when the
                // preferences file has not been flushed yet.
                let assetsPath = (directory as NSString).appendingPathComponent(
                    "Documents/contentcache/Compulsory/ios/gameassetbundles"
                )
                matched = FileManager.default.fileExists(atPath: assetsPath)
            }
            guard matched else { continue }
            let attributes = try? FileManager.default.attributesOfItem(atPath: directory)
            let modified = attributes?[.modificationDate] as? Date ?? .distantPast
            if best == nil || modified > best!.date {
                best = (path: directory, date: modified)
            }
        }

        guard let best else {
            log("patch: preference scan found no \(bundleID)")
            return nil
        }
        let granted = SandboxEscape.grantContainer(best.path)
        guard granted || containerPathIsUsable(best.path) else {
            log("patch: preference scan found \(bundleID) but the container is not readable: \(best.path)")
            return nil
        }
        log("patch: preference scan resolved \(bundleID) -> \(best.path)")
        rememberAppContainer(bundleID: bundleID, path: best.path)
        return best.path
    }

    private static func launchServicesContainerPath(bundleID: String) -> String? {
        guard let info = appInfoForBundleID(bundleID) as? [String: Any],
              info["found"] as? Bool == true,
              let path = info["container"] as? String,
              !path.isEmpty else {
            return nil
        }
        return path
    }

    private static func installedAppContainerPath(bundleID: String) -> String? {
        guard let raw = installedAppInfo() as? [String: [String: Any]] else {
            log("patch: installed-app scan unavailable")
            return nil
        }
        if let path = raw[bundleID]?["container"] as? String, !path.isEmpty {
            return path
        }
        if let match = raw.first(where: {
            $0.key.caseInsensitiveCompare(bundleID) == .orderedSame
        }), let path = match.value["container"] as? String, !path.isEmpty {
            return path
        }
        let candidates = raw.keys.filter {
            $0.localizedCaseInsensitiveContains("freefire")
                || $0.localizedCaseInsensitiveContains("garena")
        }.sorted()
        log("patch: installed-app scan has no \(bundleID); Free Fire candidates=\(candidates)")
        return nil
    }

    private static func usableAppContainerPath(
        _ raw: String,
        bundleID: String,
        source: String
    ) -> String? {
        let path = ContainerDiscoveryMerger.canonicalPath(raw)
        guard isApplicationContainerPath(path) else {
            log("patch: \(source) path is not an app container for \(bundleID): \(path)")
            return nil
        }
        let granted = SandboxEscape.grantContainer(path)
        if !granted {
            log("patch: per-container grant failed for \(source) path \(path)")
        }
        guard granted || containerPathIsUsable(path) else {
            log("patch: \(source) path is not usable for \(bundleID): \(path)")
            return nil
        }
        log("patch: \(source) resolved \(bundleID) -> \(path)")
        return path
    }

    private static func containerPathIsUsable(_ path: String) -> Bool {
        let fileManager = FileManager.default
        if fileManager.isReadableFile(atPath: metadataPath(for: path)) {
            return true
        }
        return (try? fileManager.contentsOfDirectory(atPath: path)) != nil
    }

    static func resolveAppContainerPathByMetadataScan(bundleID: String) -> String? {
        guard let path = newestContainerPath(in: appDataRoot, matching: bundleID),
              isApplicationContainerPath(path) else {
            return nil
        }
        return path
    }

    /// Drops the short-lived metadata index after an escape or a manual
    /// refresh so newly readable containers are picked up immediately.
    static func invalidateContainerIndex() {
        containerIndexLock.lock()
        containerIndexCache.removeAll()
        containerIndexLock.unlock()
    }

    /// Scans a container root once and indexes every bundle identifier to its
    /// newest container. Without this, resolving N apps re-reads the whole root
    /// N times and can stall the browser on devices with many containers.
    private static func containerPathIndex(in root: String) -> [String: String] {
        containerIndexLock.lock()
        if let cached = containerIndexCache[root],
           Date().timeIntervalSince(cached.createdAt) < containerIndexTTL {
            let paths = cached.paths
            containerIndexLock.unlock()
            return paths
        }
        containerIndexLock.unlock()

        var best: [String: (path: String, date: Date)] = [:]
        for dir in enumerateDirectories(path: root) {
            guard UUID(uuidString: (dir as NSString).lastPathComponent) != nil else { continue }
            guard let metadata = readContainerMetadata(containerPath: dir),
                  !metadata.bundleID.isEmpty else { continue }
            let canonical = ContainerDiscoveryMerger.canonicalPath(dir)
            let attributes = try? FileManager.default.attributesOfItem(atPath: canonical)
            let modified = attributes?[.modificationDate] as? Date ?? .distantPast
            if let current = best[metadata.bundleID], current.date >= modified {
                continue
            }
            best[metadata.bundleID] = (canonical, modified)
        }
        let paths = best.mapValues { $0.path }

        containerIndexLock.lock()
        containerIndexCache[root] = ContainerIndexEntry(createdAt: Date(), paths: paths)
        containerIndexLock.unlock()
        return paths
    }

    /// Container UUIDs can survive a reinstall. When metadata matches more than
    /// once, the most recently modified container is the live one.
    private static func newestContainerPath(
        in root: String,
        matching bundleID: String
    ) -> String? {
        guard let bestPath = containerPathIndex(in: root)[bundleID] else {
            return nil
        }
        if !SandboxEscape.grantContainer(bestPath) {
            log("sandbox: per-container grant failed for \(bestPath)")
        }
        return bestPath
    }

    // MARK: Primary — MobileInstallation / LSApplicationWorkspace

    static func installedAppsFromAPI() -> [InstalledApp] {
        let raw = installedAppInfo() as? [String: [String: Any]] ?? [:]
        var apps: [InstalledApp] = []
        var missingContainer = 0
        for (bundleID, info) in raw {
            var containerPath = info["container"] as? String ?? ""
            if containerPath.isEmpty {
                if let resolved = resolveAppContainerPath(
                    bundleID: bundleID,
                    allowDeepScan: false
                ) {
                    containerPath = resolved
                } else {
                    missingContainer += 1
                }
            }
            // Skip entries we cannot browse — empty path is dropped by mergers anyway.
            guard !containerPath.isEmpty else { continue }
            apps.append(InstalledApp(
                bundleID: bundleID,
                name: info["name"] as? String ?? "",
                containerPath: containerPath,
                version: info["version"] as? String ?? "",
                icon: info["icon"] as? UIImage
            ))
        }
        log("browser: LS/API apps=\(apps.count) raw=\(raw.count) missingContainer=\(missingContainer)")
        return apps
    }

    static func applicationBundleMetadataCatalog() -> [String: ApplicationBundleMetadata] {
        var catalog: [String: ApplicationBundleMetadata] = [:]
        for root in applicationBundleRoots {
            for metadata in applicationBundleMetadata(at: root.path, nested: root.nested) {
                catalog[metadata.bundleID] = metadata
            }
        }
        log("browser: app-bundle metadata resolved \(catalog.count) names")
        return catalog
    }

    static func applyingBundleMetadata(
        to apps: [InstalledApp],
        catalog: [String: ApplicationBundleMetadata]
    ) -> [InstalledApp] {
        apps.map { app in
            guard let metadata = catalog[app.bundleID] else { return app }
            return InstalledApp(
                bundleID: app.bundleID,
                name: AppDisplayNamePolicy.resolve(
                    bundleID: app.bundleID,
                    candidates: [metadata.displayName, app.name]
                ),
                containerPath: app.containerPath,
                version: app.version.isEmpty ? metadata.version : app.version,
                icon: app.icon
            )
        }
    }

    static func installedAppsFromMetadataScan(
        bundleMetadata: [String: ApplicationBundleMetadata] = [:]
    ) -> [InstalledApp] {
        var apps: [InstalledApp] = []
        for dir in enumerateDirectories(path: appDataRoot) {
            guard UUID(uuidString: (dir as NSString).lastPathComponent) != nil else { continue }
            guard let metadata = readContainerMetadata(containerPath: dir) else { continue }
            let bundleID = metadata.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ContainerBundleCandidateResolver.isValidBundleIdentifier(bundleID),
                  !bundleID.hasPrefix("systemgroup.") else { continue }
            let canonical = ContainerDiscoveryMerger.canonicalPath(dir)
            guard isApplicationContainerPath(canonical) else { continue }
            let rawInfo = appInfoForBundleID(bundleID) as? [String: Any] ?? [:]
            let catalogEntry = bundleMetadata[bundleID]
            apps.append(InstalledApp(
                bundleID: bundleID,
                name: AppDisplayNamePolicy.resolve(
                    bundleID: bundleID,
                    candidates: [
                        metadata.displayName,
                        rawInfo["name"] as? String,
                        catalogEntry?.displayName
                    ]
                ),
                containerPath: canonical,
                version: rawInfo["version"] as? String ?? catalogEntry?.version ?? "",
                icon: rawInfo["icon"] as? UIImage
            ))
        }
        log("browser: metadata scan resolved \(apps.count) app containers")
        return apps
    }

    // MARK: Application bundle metadata

    private static func applicationBundleMetadata(
        at rootPath: String,
        nested: Bool
    ) -> [ApplicationBundleMetadata] {
        let fileManager = FileManager.default
        guard let rootEntries = try? fileManager.contentsOfDirectory(atPath: rootPath) else {
            log("browser: app-bundle metadata unavailable root=\(rootPath)")
            return []
        }

        let bundlePaths: [String]
        if nested {
            bundlePaths = rootEntries.prefix(2_048).flatMap { entry -> [String] in
                guard UUID(uuidString: entry) != nil else { return [] }
                let containerPath = (rootPath as NSString).appendingPathComponent(entry)
                let children = (try? fileManager.contentsOfDirectory(atPath: containerPath)) ?? []
                return children.prefix(16).compactMap { child in
                    guard child.hasSuffix(".app") else { return nil }
                    return (containerPath as NSString).appendingPathComponent(child)
                }
            }
        } else {
            bundlePaths = rootEntries.prefix(2_048).compactMap { entry in
                guard entry.hasSuffix(".app") else { return nil }
                return (rootPath as NSString).appendingPathComponent(entry)
            }
        }

        return bundlePaths.compactMap { bundlePath in
            let infoPath = (bundlePath as NSString).appendingPathComponent("Info.plist")
            let infoSize = (try? fileManager.attributesOfItem(atPath: infoPath)[.size] as? NSNumber)?
                .int64Value ?? 0
            guard infoSize > 0, infoSize <= 2 * 1_024 * 1_024 else { return nil }
            guard let plistData = try? Data(contentsOf: URL(fileURLWithPath: infoPath)) else {
                return nil
            }
            return ApplicationBundleMetadataReader.metadata(
                from: plistData,
                localizedInfo: Bundle(path: bundlePath)?.localizedInfoDictionary
            )
        }
    }

    // MARK: LaunchServices store discovery

    static func launchServicesStoreIdentifiers() -> [String] {
        var cachePaths: [String] = []
        var seenCachePaths = Set<String>()

        func addCachePath(_ rawPath: String) {
            let path = ContainerDiscoveryMerger.canonicalPath(rawPath)
            guard !path.isEmpty, seenCachePaths.insert(path).inserted else { return }
            cachePaths.append(path)
        }

        for directory in enumerateDirectories(path: systemDataRoot) {
            guard readContainerMetadata(containerPath: directory)?.bundleID == "com.apple.lsd" else {
                continue
            }
            addCachePath((directory as NSString).appendingPathComponent("Library/Caches"))
        }
        addCachePath("/var/db/lsd")
        addCachePath("/var/mobile/Library/Caches")

        var identifiers: [String] = []
        var seenIdentifiers = Set<String>()
        let maximumCandidateCount = 65_536

        for cachePath in cachePaths where identifiers.count < maximumCandidateCount {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: cachePath)) ?? []
            for name in names where identifiers.count < maximumCandidateCount {
                guard name.hasPrefix("com.apple.LaunchServices-"),
                      name.hasSuffix("-v2.csstore") else {
                    continue
                }
                let storePath = (cachePath as NSString).appendingPathComponent(name)
                guard let size = (try? FileManager.default.attributesOfItem(atPath: storePath)[.size]) as? NSNumber,
                      size.uint64Value > 0,
                      size.uint64Value <= 64 * 1_024 * 1_024,
                      let data = try? Data(contentsOf: URL(fileURLWithPath: storePath), options: .mappedIfSafe) else {
                    continue
                }
                let remaining = maximumCandidateCount - identifiers.count
                let extracted = LaunchServicesCandidateExtractor.identifiers(from: data, limit: remaining)
                for identifier in extracted where seenIdentifiers.insert(identifier).inserted {
                    identifiers.append(identifier)
                }
                log("browser: LaunchServices store \(name) bytes=\(data.count) candidates=\(identifiers.count)")
            }
        }

        log("browser: LaunchServices store total candidates=\(identifiers.count)")
        return identifiers
    }

    static func isApplicationContainerPath(_ path: String) -> Bool {
        let canonicalRoot = ContainerDiscoveryMerger.canonicalPath(appDataRoot)
        let canonicalPath = ContainerDiscoveryMerger.canonicalPath(path)
        guard canonicalPath.hasPrefix(canonicalRoot + "/") else { return false }
        return UUID(uuidString: (canonicalPath as NSString).lastPathComponent) != nil
    }

    // MARK: Filesystem discovery

    static func enumerateDirectories(path: String) -> [String] {
        let clean = path.hasSuffix("/") ? String(path.dropLast()) : path
        guard clean.hasPrefix("/") else { return [] }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: clean),
              !names.isEmpty else {
            log("enumerate: unavailable \(clean)")
            return []
        }
        return names.map { (clean as NSString).appendingPathComponent($0) }
    }

    static func readContainerMetadata(containerPath: String) -> ContainerMetadata? {
        let metadataPath = metadataPath(for: containerPath)

        let maximumMetadataBytes = 1_048_576
        var data: Data?
        if let fd = fopen(metadataPath, "r") {
            var buffer = [UInt8](repeating: 0, count: 65536)
            var bytes: [UInt8] = []
            while bytes.count < maximumMetadataBytes {
                let n = fread(&buffer, 1, buffer.count, fd)
                if n <= 0 { break }
                let remaining = maximumMetadataBytes - bytes.count
                bytes.append(contentsOf: buffer[0..<min(n, remaining)])
            }
            fclose(fd)
            if !bytes.isEmpty { data = Data(bytes) }
        }
        if data == nil {
            let attributes = try? FileManager.default.attributesOfItem(atPath: metadataPath)
            let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
            if size > 0, size <= maximumMetadataBytes {
                data = try? Data(contentsOf: URL(fileURLWithPath: metadataPath))
            }
        }

        guard let validData = data,
              let plist = try? PropertyListSerialization.propertyList(from: validData, options: [], format: nil) as? [String: Any] else {
            return nil
        }

        let bundleID = plist["MCMMetadataIdentifier"] as? String ?? ""
        var displayName = ""
        if let info = plist["MCMMetadataInfo"] as? [String: Any] {
            displayName = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? ""
        }
        return ContainerMetadata(bundleID: bundleID, displayName: displayName)
    }

    static func metadataPath(for containerPath: String) -> String {
        (containerPath as NSString).appendingPathComponent(
            ".com.apple.mobile_container_manager.metadata.plist"
        )
    }

    static func containersFromFilesystem() -> [InstalledApp] {
        let dirs = enumerateDirectories(path: appDataRoot)
        log("browser: filesystem root=\(appDataRoot) enumerated \(dirs.count) containers")
        let apps = dirs.compactMap { dir -> InstalledApp? in
            let uuid = (dir as NSString).lastPathComponent
            guard UUID(uuidString: uuid) != nil else { return nil }
            let fallback = ContainerIdentityResolver.fallbackIdentity(containerPath: dir)
            return InstalledApp(
                bundleID: fallback.bundleID,
                name: fallback.displayName,
                containerPath: dir,
                version: "",
                icon: nil
            )
        }
        log("browser: filesystem accepted \(apps.count)/\(dirs.count) app containers")
        return apps
    }

    static func inferredApp(
        for fallback: InstalledApp,
        knownAppsByBundleID: [String: InstalledApp],
        launchServicesIdentifiers: Set<String>,
        logUnresolved: Bool = true
    ) -> InstalledApp? {
        guard UUID(uuidString: fallback.bundleID) != nil else { return fallback }

        // Read the container metadata plist directly. hotd0g grants write
        // access to the container roots, so no per-container lease is needed.
        if let metadata = readContainerMetadata(containerPath: fallback.containerPath) {
            let bundleID = metadata.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            if ContainerBundleCandidateResolver.isValidBundleIdentifier(bundleID),
               !bundleID.hasPrefix("systemgroup.") {
                let info = appInfoForBundleID(bundleID) as? [String: Any] ?? [:]
                let resolvedName = metadata.displayName.isEmpty
                    ? (info["name"] as? String ?? bundleID)
                    : metadata.displayName
                return InstalledApp(
                    bundleID: bundleID,
                    name: resolvedName,
                    containerPath: fallback.containerPath,
                    version: info["version"] as? String ?? "",
                    icon: info["icon"] as? UIImage
                )
            }
        }

        let libraryPath = (fallback.containerPath as NSString).appendingPathComponent("Library")
        let savedStatePath = (libraryPath as NSString).appendingPathComponent("Saved Application State")
        let preferencesPath = (libraryPath as NSString).appendingPathComponent("Preferences")
        let savedStates = (try? FileManager.default.contentsOfDirectory(atPath: savedStatePath)) ?? []
        let preferences = (try? FileManager.default.contentsOfDirectory(atPath: preferencesPath)) ?? []
        let strongCandidates = ContainerBundleCandidateResolver.candidates(
            savedStateNames: savedStates,
            preferenceFileNames: []
        )
        let candidates = ContainerBundleCandidateResolver.candidates(
            savedStateNames: savedStates,
            preferenceFileNames: preferences
        )

        func resolvedApp(from candidates: [String], source: String) -> InstalledApp? {
            for bundleID in candidates {
                if let known = knownAppsByBundleID[bundleID] {
                    return InstalledApp(
                        bundleID: bundleID,
                        name: known.name,
                        containerPath: fallback.containerPath,
                        version: known.version,
                        icon: known.icon
                    )
                }

                let info = appInfoForBundleID(bundleID) as? [String: Any] ?? [:]
                guard info["found"] as? Bool == true else { continue }
                return InstalledApp(
                    bundleID: bundleID,
                    name: info["name"] as? String ?? bundleID,
                    containerPath: fallback.containerPath,
                    version: info["version"] as? String ?? "",
                    icon: info["icon"] as? UIImage
                )
            }

            guard let bundleID = ContainerBundleCandidateResolver.confirmedCandidate(
                candidates: candidates,
                launchServicesIdentifiers: launchServicesIdentifiers
            ) else {
                return nil
            }
            let uuid = (fallback.containerPath as NSString).lastPathComponent
            log("browser: content+LaunchServices confirmed \(uuid) -> \(bundleID) source=\(source)")
            return InstalledApp(
                bundleID: bundleID,
                name: bundleID,
                containerPath: fallback.containerPath,
                version: "",
                icon: nil
            )
        }

        if let app = resolvedApp(from: candidates, source: "state/preferences") {
            return app
        }
        if let bundleID = strongCandidates.first {
            return InstalledApp(
                bundleID: bundleID,
                name: bundleID,
                containerPath: fallback.containerPath,
                version: "",
                icon: nil
            )
        }

        let artifactPaths = [
            (libraryPath as NSString).appendingPathComponent("SplashBoard/Snapshots"),
            (libraryPath as NSString).appendingPathComponent("Caches/Snapshots"),
            (libraryPath as NSString).appendingPathComponent("Cookies"),
            (libraryPath as NSString).appendingPathComponent("WebKit")
        ]
        let artifactNames = artifactPaths.flatMap {
            (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? []
        }
        let artifactCandidates = ContainerBundleCandidateResolver.candidates(
            savedStateNames: [],
            preferenceFileNames: [],
            artifactNames: artifactNames
        )
        if let app = resolvedApp(from: artifactCandidates, source: "artifacts") {
            return app
        }

        if logUnresolved {
            let uuid = (fallback.containerPath as NSString).lastPathComponent
            let preview = (candidates + artifactCandidates).prefix(6).joined(separator: ",")
            log("browser: unresolved \(uuid) metadata=unavailable savedStates=\(savedStates.count) preferences=\(preferences.count) artifacts=\(artifactNames.count) candidates=[\(preview)]")
        }
        return nil
    }

    static func inferUnidentifiedApps(
        in apps: [InstalledApp],
        knownApps: [InstalledApp],
        launchServicesIdentifiers: Set<String> = []
    ) -> [InstalledApp] {
        let knownByBundleID = Dictionary(knownApps.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
        var inferredCount = 0
        let result = apps.enumerated().map { index, app -> InstalledApp in
            guard UUID(uuidString: app.bundleID) != nil,
                  let inferred = autoreleasepool(invoking: {
                      inferredApp(
                        for: app,
                        knownAppsByBundleID: knownByBundleID,
                        launchServicesIdentifiers: launchServicesIdentifiers
                      )
                  }) else {
                return app
            }
            inferredCount += 1
            if inferredCount <= 5 {
                log("browser: inferred \((app.containerPath as NSString).lastPathComponent) -> \(inferred.bundleID)")
            }
            return inferred
        }
        let unresolvedCount = result.filter { UUID(uuidString: $0.bundleID) != nil }.count
        log("browser: inferred identities for \(inferredCount)/\(apps.count) merged containers; unresolved=\(unresolvedCount)")
        return result
    }

    // MARK: File browsing

    /// Cheap directory-listability probe used before a per-folder grant retry.
    static func canListDirectory(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        return path.withCString { raw in
            guard let directory = opendir(raw) else { return false }
            _ = closedir(directory)
            return true
        }
    }

    static func listFiles(at path: String) -> [FileEntry] {
        let started = Date()
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: path) else {
            log("listFiles: FAILED for \(path) errno=\(errno)")
            return []
        }
        var entries: [FileEntry] = []
        entries.reserveCapacity(items.count)
        for item in items {
            if item.hasPrefix(".") { continue }
            let full = (path as NSString).appendingPathComponent(item)
            var info = stat()
            // One lstat per entry replaces fileExists + attributesOfItem (two
            // stats). Symlinks are shown as leaves: following them can leave
            // the granted container or loop through Caches/Downloads links.
            guard full.withCString({ lstat($0, &info) }) == 0 else { continue }
            let fileType = info.st_mode & mode_t(S_IFMT)
            let isDirectory = fileType == mode_t(S_IFDIR)
            let size: Int64 = isDirectory ? Int64(-1) : Int64(info.st_size)
            let modifiedAt: Date? = info.st_mtimespec.tv_sec > 0
                ? Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
                : nil
            entries.append(
                FileEntry(
                    name: item,
                    path: full,
                    isDirectory: isDirectory,
                    size: size,
                    modifiedAt: modifiedAt
                )
            )
        }
        let elapsed = Date().timeIntervalSince(started)
        if elapsed > 0.20 {
            let milliseconds = Int(elapsed * 1000)
            log("listFiles: \((path as NSString).lastPathComponent) entries=\(entries.count) in \(milliseconds) ms")
        }
        // FileBrowserView always applies FileBrowserSortPolicy on the result,
        // so sorting here would only add a second localized sort on big
        // directories such as Free Fire's Library/Caches.
        return entries
    }

    /// Validates a remembered/scan result without a full-app index rebuild.
    /// Metadata is authoritative when readable; otherwise a listable container
    /// is accepted so a metadata permission failure does not hide the app.
    static func isUsableAppContainerPath(_ path: String, bundleID: String? = nil) -> Bool {
        let canonical = ContainerDiscoveryMerger.canonicalPath(path)
        guard isApplicationContainerPath(canonical) else { return false }
        if let metadata = readContainerMetadata(containerPath: canonical),
           !metadata.bundleID.isEmpty {
            if let bundleID, metadata.bundleID != bundleID { return false }
            return true
        }
        return containerPathIsUsable(canonical)
    }

    static func readTextFile(at path: String, limit: Int = 200_000) -> String {
        // Never map a multi-gigabyte file just to show its first lines. The
        // previous implementation loaded the whole file and truncated the
        // result, which could kill the app on a large container log or media
        // file. Read limit + 1 bytes so truncation is still detectable.
        let hardCap = 4 * 1024 * 1024
        let boundedLimit = max(1, min(limit, hardCap))
        let url = URL(fileURLWithPath: path)
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return "Unable to read file."
        }
        defer { try? handle.close() }

        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let totalSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let data: Data
        do {
            data = try handle.read(upToCount: boundedLimit + 1) ?? Data()
        } catch {
            return "Unable to read file."
        }

        let truncated = data.count > boundedLimit
        let prefix = data.prefix(boundedLimit)
        if let text = String(data: prefix, encoding: .utf8) {
            return truncated ? text + "\n… [truncated]" : text
        }
        // A UTF-16 prefix cut at an odd byte boundary cannot decode; drop the
        // dangling byte before trying the fallback encoding.
        let evenCount = prefix.count - (prefix.count % 2)
        if evenCount > 0,
           let text = String(data: prefix.prefix(evenCount), encoding: .utf16) {
            return truncated ? text + "\n… [truncated]" : text
        }
        let reportedSize = totalSize > 0 ? totalSize : Int64(data.count)
        return "Binary data (\(reportedSize) bytes) — not text."
    }
}

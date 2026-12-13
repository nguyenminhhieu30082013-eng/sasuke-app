import Foundation

/// Thin Swift wrapper around the hotd0g sandbox escape supplied with the
/// project. hotd0g is the only escape layer in this build: it resolves
/// VoiceShortcuts bookmarks and consumes PhotosFileProvider sandbox
/// extensions for the container roots. Access is per-process, so a relaunch
/// always needs a fresh escape.
enum SandboxEscape {
    private(set) static var lastMethod = "hotd0g"

    private static var recoveredBundleID: String?
    private static var recoveredContainerPath: String?
    private static let recoveryLock = NSLock()

    static let carrierBookmarkKey = "hotd0g.carrierBookmark"

    static var hasSavedCarrierBookmark: Bool {
        guard let data = UserDefaults.standard.data(forKey: carrierBookmarkKey) else {
            return false
        }
        return !data.isEmpty
    }

    /// 0 = no carrier yet, 1 = real `fp:` bookmark, 2 = plain bookmark that
    /// gets a synthetic FileProvider identifier. The shim builds a fallback
    /// carrier from the app's own Documents directory when nothing was picked.
    static var carrierKind: Int {
        Int(hotd0g_carrier_kind())
    }

    /// Loads a previously selected Files bookmark before the first escape
    /// attempt. The bookmark replaces the hardcoded Mobile Documents carrier
    /// path, which is absent when iCloud Drive is not set up.
    static func loadSavedCarrierBookmark() {
        guard let data = UserDefaults.standard.data(forKey: carrierBookmarkKey),
              !data.isEmpty else {
            return
        }
        guard applyCarrierBookmark(data) else {
            UserDefaults.standard.removeObject(forKey: carrierBookmarkKey)
            log("sandbox: saved carrier bookmark is no longer usable; cleared")
            return
        }
    }

    /// Stores a bookmark selected from the Files app. Both real FileProvider
    /// bookmarks and plain local bookmarks are accepted: the shim injects a
    /// synthetic `fp:` identifier for the latter.
    @discardableResult
    static func setCarrierBookmark(_ data: Data) -> Bool {
        guard !data.isEmpty, applyCarrierBookmark(data) else {
            log("sandbox: carrier bookmark rejected — \(lastErrorDetail())")
            return false
        }
        UserDefaults.standard.set(data, forKey: carrierBookmarkKey)
        log("sandbox: FileProvider carrier bookmark saved")
        return true
    }

    /// Drops the saved bookmark and returns to the built-in carrier chain
    /// (iCloud Drive when present, otherwise the app's own container).
    static func clearCarrierBookmark() {
        UserDefaults.standard.removeObject(forKey: carrierBookmarkKey)
        hotd0g_set_carrier_bookmark(nil, 0)
        log("sandbox: carrier bookmark cleared")
    }

    private static func applyCarrierBookmark(_ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            return hotd0g_set_carrier_bookmark(base, data.count) == 0
        }
    }

    static func isApplicable(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        ExploitSupportPolicy.isSupported(
            major: major,
            minor: minor,
            patch: patch,
            build: build
        )
    }

    /// Combined read/write probe. The bridge keeps a verified proof path, so
    /// repeated calls are O(1) instead of walking the Application directory.
    /// `fresh` re-arms the probes for a manual retry; the bridge keeps the
    /// proof but revalidates it with one metadata open.
    static func accessFlags(fresh: Bool = false) -> Int {
#if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("--simulate-access") ? 3 : 0
#else
        if fresh {
            hotd0g_invalidate_access_cache()
        }
        return Int(hotd0g_access_flags())
#endif
    }

    static func hasSandboxAccess(fresh: Bool = false) -> Bool {
#if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--simulate-access")
#else
        if accessFlags(fresh: fresh) != 0 {
            return true
        }
        return recoveredPathIsReadable()
#endif
    }

    /// Strict read check used before skipping a fresh escape. A write-only
    /// result still needs another pass because the browser lists directories.
    static func hasReadAccess(fresh: Bool = false) -> Bool {
#if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--simulate-access")
#else
        if (accessFlags(fresh: fresh) & 1) != 0 {
            return true
        }
        return recoveredPathIsReadable()
#endif
    }

    /// Human-readable failure from the last bridge call.
    static func lastErrorDetail() -> String {
        hotd0g_last_error().map { String(cString: $0) } ?? "unknown"
    }

    /// A direct grant that was verified after the aggregate root probes failed.
    static func recoveredPath(forBundleID bundleID: String) -> String? {
        recoveryLock.lock()
        let currentBundleID = recoveredBundleID
        let path = recoveredContainerPath
        recoveryLock.unlock()
        guard currentBundleID == bundleID, let path, containerLooksReadable(path) else {
            return nil
        }
        return path
    }

    /// Requests a read-write extension for one resolved container. The bridge
    /// caches successful grants, so repeated resolutions are cheap.
    static func grantContainer(_ path: String) -> Bool {
#if targetEnvironment(simulator)
        return true
#else
        guard !path.isEmpty else { return false }
        return path.withCString { hotd0g_grant_path($0) == 0 }
#endif
    }

    /// Runs hotd0g on a background thread. Returns true when a foreign app
    /// container is readable or writable afterwards; a write-only result still
    /// lets per-container grants open individual patch targets.
    static func run() -> Bool {
#if targetEnvironment(simulator)
        log("sandbox: hotd0g is unavailable on Simulator; use a physical device")
        return false
#else
        if hasReadAccess() {
            lastMethod = "hotd0g"
            log("sandbox: existing read access is still active; skipping escape")
            return true
        }

        log("sandbox: ===== hotd0g escape =====")
        log("sandbox: connecting VoiceShortcuts and granting container roots…")

        // The bridge owns the retry policy: it verifies the roots, clears a
        // stale grant cache and retries once. Doing a second full retry here
        // doubled the worst-case delay when a version was unsupported.
        let result = hotd0g_escape()
        // hotd0g_escape already cleared and rebuilt its proofs. Calling
        // `fresh: true` here would throw that proof away and rescan hundreds
        // of containers immediately after a successful grant.
        let flags = accessFlags()

        if flags != 0 {
            lastMethod = "hotd0g"
            ContainerStore.invalidateContainerIndex()
            log("sandbox: OK — hotd0g granted container access (result=\(result))")
            if (flags & 1) == 0 {
                log("sandbox: warning — read probe still blocked; write access is active, per-container grants will be used")
            }
            if hotd0g_write_active() == 0 {
                log("sandbox: note — container roots are read-only; per-container grants will be requested for patch targets")
            }
            log("sandbox: ===== COMPLETE — sandbox access active =====")
            return true
        }

        // Root tokens can fail while a direct PhotosFileProvider grant for one
        // app container still works. Resolve a few known containers through
        // LaunchServices and verify the grant before declaring failure.
        log("sandbox: root probes failed; trying direct container grants…")
        if recoverKnownContainerAccess() {
            lastMethod = "hotd0g (direct)"
            ContainerStore.invalidateContainerIndex()
            log("sandbox: OK — direct container access verified")
            log("sandbox: ===== COMPLETE — sandbox access active (direct) =====")
            return true
        }

        let detail = hotd0g_last_error().map { String(cString: $0) } ?? "unknown"
        if detail.localizedCaseInsensitiveContains("no carrier") {
            log("sandbox: no FileProvider carrier — pick a folder in Settings → Carrier FileProvider")
        }
        log("sandbox: FAILED — hotd0g returned \(result), detail=\(detail)")
        return false
#endif
    }

    // MARK: - Direct container recovery

    private static func recoveredPathIsReadable() -> Bool {
        recoveryLock.lock()
        let path = recoveredContainerPath
        recoveryLock.unlock()
        guard let path else { return false }
        return containerLooksReadable(path)
    }

    private static func canonicalContainerPath(_ path: String) -> String {
        path.hasPrefix("/private/var/") ? String(path.dropFirst("/private".count)) : path
    }

    private static func containerLooksReadable(_ path: String) -> Bool {
        let fileManager = FileManager.default
        let metadata = (path as NSString).appendingPathComponent(
            ".com.apple.mobile_container_manager.metadata.plist"
        )
        if fileManager.isReadableFile(atPath: metadata) {
            return true
        }
        return (try? fileManager.contentsOfDirectory(atPath: path)) != nil
    }

    private static func recoverKnownContainerAccess() -> Bool {
        var candidates: [(bundleID: String, path: String)] = []
        var seenPaths = Set<String>()
        let ownBundleID = Bundle.main.bundleIdentifier
        let ownContainer = canonicalContainerPath(NSHomeDirectory())

        func addCandidate(bundleID: String, info: [String: Any]?) {
            guard candidates.count < 8,
                  bundleID != ownBundleID,
                  let path = info?["container"] as? String,
                  !path.isEmpty,
                  canonicalContainerPath(path) != ownContainer,
                  seenPaths.insert(path).inserted else {
                return
            }
            candidates.append((bundleID, path))
        }

        func addDirectCandidate(path: String) {
            guard candidates.count < 8,
                  !path.isEmpty,
                  canonicalContainerPath(path) != ownContainer,
                  seenPaths.insert(path).inserted else {
                return
            }
            candidates.append((bundleID: "", path: path))
        }

        for bundleID in ["com.garena.ffvn", "com.apple.mobilesafari"] {
            addCandidate(
                bundleID: bundleID,
                info: appInfoForBundleID(bundleID) as? [String: Any]
            )
        }

        // LaunchServices can return an empty table on iOS 27 even though the
        // containers are browsable. Enumerate the granted root directly so a
        // direct PhotosFileProvider grant still has candidates to try.
        if candidates.count < 8 {
            let appDataRoot = NSHomeDirectory()
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: appDataRoot)) ?? []
            for entry in entries where candidates.count < 8 {
                guard UUID(uuidString: entry) != nil else { continue }
                addDirectCandidate(
                    path: (ContainerStore.appDataRoot as NSString).appendingPathComponent(entry)
                )
            }
        }

        if candidates.count < 8,
           let raw = installedAppInfo() as? [String: [String: Any]] {
            for (bundleID, info) in raw {
                if candidates.count >= 8 { break }
                addCandidate(bundleID: bundleID, info: info)
            }
        }

        func priority(_ bundleID: String) -> Int {
            if bundleID == "com.garena.ffvn" { return 0 }
            if bundleID == "com.apple.mobilesafari" { return 1 }
            if bundleID.hasPrefix("com.apple.") { return 3 }
            return 2
        }
        candidates.sort {
            let left = priority($0.bundleID)
            let right = priority($1.bundleID)
            if left != right { return left < right }
            return $0.bundleID < $1.bundleID
        }

        for candidate in candidates {
            if grantContainer(candidate.path), containerLooksReadable(candidate.path) {
                var resolvedBundleID = candidate.bundleID
                if resolvedBundleID.isEmpty,
                   let metadata = ContainerStore.readContainerMetadata(
                       containerPath: candidate.path
                   ) {
                    resolvedBundleID = metadata.bundleID
                }
                recoveryLock.lock()
                recoveredBundleID = resolvedBundleID
                recoveredContainerPath = candidate.path
                recoveryLock.unlock()
                let label = resolvedBundleID.isEmpty ? candidate.path : resolvedBundleID
                log("sandbox: direct grant verified for \(label)")
                return true
            }
        }
        return false
    }
}

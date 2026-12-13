# Changelog

## [2.3.11] - 2026-12-13

### Fixed

- Free Fire VN (`com.garena.ffvn`) folder listing now uses one `lstat` per
  entry instead of `fileExists` plus `attributesOfItem`, removes the duplicate
  localized sort that the browser immediately repeated, and treats symlinks as
  leaves so cache links cannot leave or loop through the granted container.
- Directory sizes are bounded to 32 folders per page, 3,000 entries and six
  levels per folder, with a 200 ms deadline each. A partial walk is shown as an
  unavailable size instead of walking an entire Free Fire cache tree for a row
  subtitle.
- Folder loads are generation-gated and cancelled on disappear. Navigating
  quickly through Free Fire directories no longer stacks several unbounded
  recursive scans on the same container.
- If the root token cannot list a deep folder, the browser probes listability
  and requests one grant for that exact folder before retrying the listing.

### Changed

- The pinned Free Fire entry is shown from the last verified container before
  the full catalog scan and prefers a live merged result over a repeated deep
  resolve.
- Version strings aligned to 2.3.11 (build 27).

## [2.3.10] - 2026-12-13

### Fixed

- The VoiceShortcuts handshake no longer gates the escape on
  `getVoiceShortcutsWithCompletion:`. That call enumerates the Shortcuts
  database and can block for longer than the timeout on a cold or busy daemon,
  so a working resolver was reported as `harness control did not reply`.
  The probe now resolves a bookmark for the app's own temporary folder, the
  same XPC path the exploit uses, and accepts any completion as proof that the
  daemon is alive.
- The probe uses a 5 s first window and 8 s retries on fresh connections, and
  the final retry rebuilds the interface from the local protocol declaration.
  A slow first connection therefore no longer burns three short 2.5/4/5 s
  windows and fails while the daemon is still starting.
- A failed connection now reads the signature's `application-identifier` and
  signing identifier. If the bundle id seen by siriactionsd does not match the
  installed bundle id, the error names both IDs and tells the user to re-sign
  with Match provisioning identifier instead of showing a generic XPC error.
- Connection attempts keep failed transports in the retirement list, so a late
  reply or invalidation callback cannot touch a released connection.

### Changed

- Version strings aligned to 2.3.10 (build 26).

## [2.3.9] - 2026-12-13

### Fixed

- VoiceShortcuts XPC connection setup retries the complete handshake up to
  three times with a 250/750 ms backoff and a fresh connection generation per
  attempt. A daemon that is still starting on a cold boot, or restarting after
  jetsam, no longer leaves the app stuck on `sandbox.error.xpc` until a
  relaunch.
- A proxy `NSError` now marks its connection dead, so the next grant rebuilds
  the transport instead of talking to an invalidated proxy.
- Retired connections are kept until process exit; the old eight-entry trim
  could release a connection while a proxy call was still in flight.
- A `resolveBookmarkData:` timeout marks only the generation that made the
  call (never a replacement) and the bookmark route retries once on a fresh
  connection. Late callbacks from a retired connection are ignored.
- `hd_read` no longer allocates `maxBytes` blindly. It is `pread`-based,
  hard-capped at 32 MiB per call, bounded by the actual file size, handles
  `EINTR` and short reads, rejects non-regular files and reports `nextOffset`
  and `hasMore`.
- `ContainerStore.readTextFile` reads at most `limit + 1` bytes instead of
  loading the whole file before truncating, with a 4 MiB safety cap.

### Changed

- Version strings aligned to 2.3.9 (build 25), including the Xcode project
  settings that still carried the older 2.3.5/21 values.

## [2.3.8] - 2026-12-13

### Fixed

- `SettingsView`, `PatchProjectsView`, `PatchProjectEditorView` and
  `AppDataBrowserView` no longer call `Section(language.text(...))`. `Section`
  only takes a `LocalizedStringKey`, so all nine call sites were compile
  errors; they now use the `Section { ... } header: { Text(...) }` builder
  form.
- `SandboxEscape.recoverKnownContainerAccess()` referenced an undeclared
  `appDataRoot`. The directory scan now uses `ContainerStore.appDataRoot`,
  the `/private/var/mobile/Containers/Data/Application` root that the
  PhotosFileProvider grant actually exposes.
- `FileOperationCoordinator` and `PatchProjectStore` declare
  `ObservableObject`/`@Published` with only `import Foundation`; both now
  import Combine.

### Changed

- Version strings aligned to 2.3.8 (build 24).

## [2.3.7] - 2026-12-13

### Fixed

- A late invalidation callback from an old VoiceShortcuts connection can no
  longer mark the replacement connection dead. Connections carry a
  generation, and retired connections stay alive until exit so an in-flight
  proxy call cannot be released underneath its caller.
- Read probes no longer allocate an array containing every entry in a
  container root. They walk with `readdir` and stop at the first readable
  metadata plist.
- A failed read probe is cached for one second, and a successful grant clears
  that entry. Launch no longer repeats the same root scan for status, auto-run
  and escape start.
- A manual access refresh keeps the last verified proof and revalidates it
  with one `open()` instead of dropping it and rescanning hundreds of
  containers.
- If the proof was dropped but an individual container grant is still in the
  bridge cache, that path is republished as the root proof without a scan.
- Negative write probes are cached for five seconds, so a read-only build no
  longer retries 64 container writes on every foreground refresh.
- The diagnostic entry count in the `fid=` route stops at 1024 entries
  instead of walking an arbitrarily large directory to the end.

### Changed

- `SandboxEscape.run()` no longer clears the bridge proof before the initial
  check or after a successful escape; both paths now use the proof the bridge
  just validated.
- Version strings aligned to 2.3.7 (build 23).


## [2.3.6] - 2026-12-13

### Fixed

- Sandbox access checks no longer walk the whole Application/AppGroup
  directory on every UI refresh. The bridge keeps a verified proof path and
  revalidates it with one metadata open; repeat checks are O(1).
- The fid= fallback no longer builds a 1.2-million-entry inode map. It caches
  only the requested paths, walks from the deepest visible ancestor, and uses
  one early-exit inode lookup with a two-second budget instead of a ten-second
  full sweep.
- An invalidated VoiceShortcuts XPC connection is detected and rebuilt instead
  of being reused until the app is relaunched.
- A PhotosFileProvider grant is accepted when the requested path opens after
  the token is consumed, even if the daemon spells the resolved URL
  differently. This removes a false failure that fell through to slower routes.
- Missing optional roots (PluginKitPlugin and friends) are skipped before any
  expensive grant attempt.
- The Swift escape no longer performs a second full retry after the bridge has
  already retried; unsupported versions fail faster.

### Changed

- Combined access probe (`hotd0g_access_flags`) plus cached write probing.
- Grant routes now try the cheap bookmark route before the inode route.
- XPC timeouts reduced from 8 s to 5 s for the control call and 4 s for grants.
- Installed-app enumeration is cached for two seconds, so one browser refresh
  does not enumerate LaunchServices several times.
- Version strings aligned to 2.3.6 (build 22).


## [2.3.5] - 2026-12-12

### Fixed

- Opening a `.3105` from Files now imports immediately at the dashboard root.
  The import request is consumed atomically, so the native sheet and the
  dashboard cannot both import the same file.
- Bundled `.3105` patches are written atomically one file at a time. A single
  protected or damaged destination no longer aborts the whole import, and the
  old remove-then-copy step can no longer fail with a file-protection error.
- Re-importing a package whose previous library path disappeared no longer
  fails before the new package is written.
- A second import started while the unlock sheet is open is queued instead of
  replacing the pending password-protected package. Dismissing that sheet no
  longer clears the busy flag of an import that is already running.

### Changed

- Version strings aligned to 2.3.5 (build 21).

## [2.3.4] - 2026-12-12

### Fixed

- Importing a `.3105` package no longer fails when another package in the
  library writes the same target. The library can hold alternative patches;
  Apply restores the active overlapping package before writing a new one.
- Opening a `.3105` from Files now imports at the app root, so it works while
  the SASUKE dashboard is on screen instead of waiting for the native Installed
  tab to appear.
- Import completion, duplicate/overlap errors and invalid-format errors now
  show the store alert at the root. Password-protected imports present the
  unlock sheet from the same root modifier.
- The native patch detail screen now restores active overlapping patches
  before applying the selected package, matching the dashboard behavior.
- Picker lookup uses the exported
  `com.yangjiii.3105.patch-package` type before falling back to the filename
  extension.

### Changed

- Version strings aligned to 2.3.4 (build 20).


## [2.3.3] - 2026-12-12

### Fixed

- Apply can now resolve `com.garena.ffvn` when LaunchServices returns an empty
  app table and the normalized container metadata is unreadable. The resolver
  probes `Library/Preferences/com.garena.ffvn.plist`, the saved-state folder and
  the Free Fire asset layout directly, then grants the newest matching
  container.
- The content-scan fallback no longer requires the `allApplications` table or
  the LaunchServices cache to contain the bundle ID. A single-proxy hit is
  enough, which matches how the browser already infers the container.
- The browser now persists the Free Fire container it resolved, so Apply reuses
  that verified path instead of repeating a scan that can come back empty.
- Fixed the dashboard bundled-patch error log printing the literal
  `\(error.localizedDescription)` instead of the actual error message.

### Changed

- Version strings aligned to 2.3.3 (build 19).


## [2.3.2] - 2026-12-12

### Fixed

- Patch Apply now resolves the target container through the active direct
  hotd0g grant and `LSApplicationProxy.dataContainerURL` before falling back to
  the metadata scan. Apply used to report `app_unavailable` on builds where the
  browser could open Free Fire but the aggregate metadata scan could not read
  the container root.
- The app list and the pinned Free Fire entry prefer the live LaunchServices
  container URL, so a leftover container from a reinstall cannot shadow the
  active app.
- The dashboard restores an active patch on the same target before applying a
  different mod, and tapping the active mod restores it instead of failing with
  `target_occupied` or `already_applied`.
- Patch errors in the dashboard now show the localized message and bundle/path
  instead of a raw localization key.
- When the single-proxy LaunchServices call fails, Apply now reads the same
  `allApplications` table the file browser uses, and retries the hotd0g escape
  on the worker thread if sandbox access is not active yet.
- If the container metadata plist is also unreadable, Apply identifies the
  container from saved-state/preferences evidence and uses the newest confirmed
  match instead of reporting `app_unavailable`.


## [2.3.1] - 2026-12-12

### Fixed

- The sandbox no longer fails with `no carrier` when the device has no iCloud
  Drive. If `/Mobile Documents` is absent, hotd0g now bookmarks the app's own
  Documents directory and injects the PhotosFileProvider identifier itself.
  A plain bookmark is accepted too: the VoiceShortcuts resolver does not verify
  the `fp:` blob, so the escape works without a real FileProvider bookmark.
- The carrier picker is a real `UIDocumentPickerViewController` sheet with
  folder and file modes. It opens in the app's Documents folder and creates a
  sample file, so a pick is always possible under On My iPhone → 3105.
- Saving a bookmark is accepted for both real `fp:` bookmarks and plain local
  bookmarks; Settings shows which kind is active and can clear it.

### Changed

- Version strings aligned to 2.3.1 (build 16).

## [2.3.0] - 2026-12-12

### Added

- Settings now has an **iCloud Drive carrier** picker. Selecting any file in
  iCloud Drive creates a real FileProvider bookmark and passes it to hotd0g,
  bypassing the hardcoded `/Mobile Documents` path that returns `ENOENT` on
  iOS 27.0.0 in the reported log.
- The shim accepts the carrier bookmark through a small override API and
  validates that it contains a FileProvider record before saving it. Original
  exploit logic is unchanged; the built-in CloudDocs path remains the fallback.

### Changed

- Version strings aligned to 2.3.0 (build 15).

## [2.2.3] - 2026-12-12

### Added

- `no carrier` failures now explain that the iCloud Drive carrier is missing and
  show the exact fix (turn on iCloud Drive, open Files → iCloud Drive, retry).
- XPC and no-access failures get localized, actionable messages in Settings and
  the sandbox banner.

### Changed

- Version strings aligned to 2.2.3 (build 14).

## [2.2.2] - 2026-12-12

### Added

- When the aggregate root probes fail, the app resolves known app containers
  through LaunchServices and verifies a direct PhotosFileProvider grant. A
  verified direct grant (for example `com.garena.ffvn`) keeps the sandbox
  usable for that container instead of failing the whole session.
- The recovered Free Fire container is used by the browser even when the
  metadata scan cannot read the Application root.
- Each grant now falls back from the PhotosFileProvider route to the bookmark
  route before reporting failure.

### Changed

- Version strings aligned to 2.2.2 (build 13).

## [2.2.1] - 2026-12-12

### Added

- The exact `hotd0g_last_error()` detail is shown in Settings and in the
  sandbox banner, so a failed escape reports the failing stage instead of only
  `FAILED sandbox (-1)`.

### Changed

- Version strings aligned to 2.2.1 (build 12).

## [2.2.0] - 2026-12-12

### Fixed

- The escape now retries once with a cleared grant cache when the first pass
  cannot verify access, then grants a bounded sample of real app containers
  directly. This recovers devices where the root token only resolves one level.
- A write-only result is accepted as working access instead of failing the
  whole escape, while the strict read probe still controls the fast skip.
- Container metadata resolution is indexed once per root with a short TTL, so
  listing N apps no longer rescans the root N times. Browser reloads carry a
  generation token so a stale scan cannot overwrite newer results.
- The app re-checks access when returning to the foreground and can run one
  fresh escape attempt without a relaunch.
- Cached grants are checked before opening VoiceShortcuts, avoiding needless
  XPC connections when a container was already granted.

### Changed

- Removed the Credits section and all credit strings from Settings.
- Version strings aligned to 2.2.0 (build 11).

## [2.1.1] - 2026-12-12

### Fixed

- Sandbox success no longer depends on writing a probe file at the
  app-container root. The bridge now verifies read access by opening a foreign
  container's metadata plist, and checks write access separately.
- Per-container read-write extensions are requested when a target is resolved
  or a file browser opens, with a cache so repeated resolution is cheap. This
  keeps patching usable when the root token is read-only.
- The app's own container is excluded from both probes, preventing a false
  "sandbox active" result.

### Changed

- Version strings aligned to 2.1.1 (build 10).

## [2.1.0] - 2026-12-12

### Changed

- Replaced the whole sandbox stack with the uploaded hotd0g payload.
  `ThreeOneOSFive/sandbox/Hotd0gShim.{h,m}` are byte-identical to upstream
  (`sha256 898721d8…` and `d79c3879…`); `hotd0g_bridge.m` is the only glue.
- Container discovery now reads
  `.com.apple.mobile_container_manager.metadata.plist` after hotd0g grants the
  container roots. No per-container lease is required.
- App listing, App Group/System Group resolution, LaunchServices cache lookup
  and file browsing use plain filesystem reads under the granted roots.
- Bundle identifier changed to `com.yangjiii.3105`; the keychain service follows
  it. MHA-C2 no longer exists, so the private MobileHouseArrest ID is gone.
- Support policy is hotd0g-only: iOS 16.0–27.3 (RC).
- Version strings aligned to 2.1.0 (build 9).

### Removed

- `exploit/bad_query.{c,h}`, `exploit/mcm_bridge.{m,h}` and the MHA-C2 leases.
- The entire `kexploit/` tree, `helpers/KernelExploit.swift` and
  `helpers/SBX.swift`.
- Dead kernel/MHA/bad_query localization and credit entries.

### Kept

- hotd0g app/group container browser, file manager and ZIP tools.
- `.3105` patch create/import/apply/inspect/restore/reset with SHA-256 journal.
- A pinned `com.garena.ffvn` entry in the Files tab.

## [2.0-sbx] - 2026-12-12

### Removed

- Repository marketplace, sources, search, featured/new sections and package
  download/install flows.
- Wallpaper Lab, `.tendies` installation and PosterBoard reset UI.
- Dialer theme packages, Cleaner catalog/service/UI and built-in feature toggles.
- Onboarding, update checker, display-identity attribution and repository-only
  helper code.
- Repository/wallpaper/cleaner documentation and screenshots.

### Kept

- App/App Group container browser, file manager and ZIP tools.
- `.3105` patch create/import/apply/inspect/restore/reset with SHA-256 journal.
- A pinned `com.garena.ffvn` entry in the Files tab.

### Changed

- UI reduced to two tabs: Files and Installed patches.
- Sandbox status banner with retry added to the Files tab.

## [1.0.1] - 2026-08-15

See the upstream 3105 history for the original release notes.

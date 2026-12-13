# Sandbox replacement report

## Input

- Archive: `sandbox_15.-27.3.zip`
- SHA-256: `45caca0e66084519946966549d619dcba4c32dc7b2f09a4f272987b02caea082`
- Upstream tree inside: `hotd0g-main/`

## Payload and carrier hook

The upstream hotd0g grant mechanism is unchanged. The shim adds an optional
carrier-bookmark override (`hd_set_carrier_bookmark`,
`hd_carrier_bookmark_valid`) so a FileProvider bookmark picked from Files can
replace the hardcoded `/Mobile Documents` path when that path is absent. Since
2.3.6 it also caches requested inodes instead of building a full-volume map and
rebuilds an invalidated VoiceShortcuts XPC connection. 2.3.7 adds a connection
generation guard, keeps retired connections alive while calls are in flight,
and caches failed read probes for one second. 2.3.9 retries the whole
VoiceShortcuts handshake three times with a 250/750 ms backoff, marks a proxy
dead on an asynchronous `NSError`, scopes timeout invalidation to the exact
connection generation, and bounds `hd_read` to a 32 MiB `pread` chunk. 2.3.10 probes the connection with `resolveBookmarkData:` on the app's own
temporary folder instead of the slow `getVoiceShortcutsWithCompletion:` call,
retries at 5/8/8 seconds, falls back to the local protocol declaration, and
reports a signature/install bundle-id mismatch on failure.

Current shim SHA-256:

| Path | SHA-256 |
| --- | --- |
| `ThreeOneOSFive/sandbox/Hotd0gShim.m` | `1d27a881c583bc00306af6806af4e5afc92a23305179301d855704b91611cea7` |
| `ThreeOneOSFive/sandbox/Hotd0gShim.h` | `1d1af3aca6dced07ebab47bbbf387b52dff06bd02e8fe77eb3884e4b6ae16012` |

`hotd0g_bridge.{h,m}` is 3105 glue: it grants the container roots, keeps a
verified read-proof path so access checks are O(1), runs bounded read/write
probes and exposes `hotd0g_escape`, `hotd0g_access_flags`,
`hotd0g_access_active`, `hotd0g_write_active`, `hotd0g_last_error` and
`hotd0g_set_carrier_bookmark` to Swift.

## Removed sandbox layers

- `ThreeOneOSFive/exploit/bad_query.c`
- `ThreeOneOSFive/exploit/bad_query.h`
- `ThreeOneOSFive/exploit/mcm_bridge.m`
- `ThreeOneOSFive/exploit/mcm_bridge.h`
- `ThreeOneOSFive/helpers/KernelExploit.swift`
- `ThreeOneOSFive/helpers/SBX.swift`
- `ThreeOneOSFive/kexploit/` (entire kernel exploit tree)

No MHA-C2, `bad_query`, kernel R/W or fallback remains. The bundle identifier is
`com.yangjiii.3105`, so the app no longer impersonates
`com.apple.mobile.MobileHouseArrest`.

## Runtime flow

1. `SandboxEscape.run()` checks for existing read access.
2. `hotd0g_escape()` connects to `com.apple.siri.VoiceShortcuts.xpc`, forges the
   bookmark, traverses `PhotosFileProvider` and consumes a read-write sandbox
   extension for each container root.
3. Success is reported when a foreign container's metadata plist can be read;
   write capability is probed separately. Resolving a target or opening the file
   browser requests a cached read-write extension for that exact container.
   Repeated status checks reuse the verified proof path; a failed probe is
   remembered for one second so launch does not scan the root three times.
4. `ContainerStore` finds apps by reading
   `.com.apple.mobile_container_manager.metadata.plist` under the granted roots.
5. `DevicePatchService` writes patches into the resolved containers.

## Compatibility

- hotd0g upstream: iOS 15.0–27.3 (RC).
- This app: iOS 16.0 minimum, verified 16.0–27.3 (RC).
- Extensions are per process and non-persistent: escape after every launch.
- No private entitlement and no MHA bundle ID are required.

## Build checklist (macOS)

1. Xcode 15/16 or newer with the matching iOS SDK.
2. Select a team; bundle ID `com.yangjiii.3105` or your own.
3. `./build_ipa.sh` for an unsigned IPA, or Archive → Enterprise for signing.
4. On device: wait for the sandbox banner to report OK, then open
   **Free Fire VN** (`com.garena.ffvn`).

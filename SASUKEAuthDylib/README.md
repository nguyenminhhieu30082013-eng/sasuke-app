# SASUKE Auth Dylib (iOS arm64)

A loadable iOS dynamic library that displays the existing Tinh Bat Luc KEY page in WKWebView and establishes a native session with the existing Worker.

## Existing Worker contract

- KEY page: https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/
- New Admin-generated KEY format: `tinhbatluc-app-xxxxx` (the Worker accepts the exact generated key; previously issued keys remain valid).
- Native verification: POST /api/native/verify
- Existing-session validation: GET /api/native/session
- The existing page creates a 48-character hexadecimal device ID in localStorage.TBL_DEVICE_ID.
- The dylib observes the successful /repo navigation, then independently verifies the same key/device pair with the native endpoint before reporting success.

## Build

Run the GitHub Actions workflow named "Build SASUKE Auth Dylib". It targets iOS 15.0+ arm64 and uploads the Mach-O dynamic library, C header, and source archive.

## Host-app integration

A dylib is a library, not an installable iOS app. The host app must embed and code-sign it (or link/load it through its own Xcode target), then call the exported C entry point. This library does not self-inject into arbitrary apps.

Include SASUKEAuth.h in the host target and link/embed SASUKEAuth.dylib:

    #include "SASUKEAuth.h"
    static void auth_finished(int32_t success) {
        if (success) {
            // Continue into the host app's protected UI.
        }
    }
    SASUKEAuthSetCompletion(auth_finished);
    SASUKEAuthStart();

The completion callback receives 1 only after the Worker issues a valid native token or validates a stored token. The token is stored in Keychain service com.sasuke.key-auth, account verified-key. The server-issued session expiry is stored in UserDefaults key sasuke.key.expiry.

## Important

- The .dylib cannot be installed or launched by itself. iOS requires a host app, embedding, and valid code signing.
- The library does not bypass signing, app protections, or the KEY server. It must be integrated into an app you own/control.
- The build artifact is unsigned; the containing app must sign the embedded library during its normal signing process.

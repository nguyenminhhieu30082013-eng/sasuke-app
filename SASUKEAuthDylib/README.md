# 𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽 Dylib (iOS arm64)

Standalone branded dynamic library output: `TinhBatLuc.dylib`.

This library displays the existing Tinh Bat Luc KEY page in WKWebView and establishes a native session with the existing Worker.

## Existing Worker contract

- KEY page: https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/
- Native verification: POST /api/native/verify
- Existing-session validation: GET /api/native/session
- The dylib observes the successful /repo navigation, then independently verifies the same key/device pair with the native endpoint before reporting success.

## Build

Run the GitHub Actions workflow named "Build 𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽 Dylib". It targets iOS 15.0+ arm64 and uploads:
- `TinhBatLuc.dylib`
- `TinhBatLuc.h`
- `TinhBatLuc-source.zip`

## Host-app integration

A dylib is a library, not an installable iOS app. The host app must embed and code-sign it (or link/load it through its own Xcode target), then call the exported C entry point. This library does not self-inject into arbitrary apps.

Include `TinhBatLuc.h` in the host target and link/embed `TinhBatLuc.dylib`. The header preserves the exported C API names `SASUKEAuthSetCompletion`, `SASUKEAuthStart`, and `SASUKEAuthStop` for compatibility.

The completion callback receives 1 only after the Worker issues a valid native token or validates a stored token. The first app launch displays the KEY page. When the app enters background, the dylib persists the background timestamp; returning in under 60 seconds keeps the current session, while returning after 60 seconds (including after the app was terminated while backgrounded) displays the KEY page again and requires the hosted page's verify action. The last submitted KEY is stored in Keychain service `com.sasuke.key-auth`, account `remembered-key`, and is prefilled into the hosted KEY form. The native token and server-issued expiry may still be stored for compatibility, but are not used to bypass a required KEY prompt.

## Important

- The .dylib cannot be installed or launched by itself. iOS requires a host app, embedding, and valid code signing.
- The library does not bypass signing, app protections, or the KEY server. It must be integrated into an app you own/control.
- The build artifact is unsigned; the containing app must sign the embedded library during its normal signing process.

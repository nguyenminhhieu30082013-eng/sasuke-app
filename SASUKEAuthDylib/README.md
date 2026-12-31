# Tịnh Bất Lực Authentication Dylib (iOS arm64)

This is the original SASUKE authentication dylib mechanism connected to the Tịnh Bất Lực KEY service.

## Tịnh Bất Lực Worker contract

- KEY page: https://tinhbatluc-key.hk5ypn8wvy-437.workers.dev/
- Verification endpoint: POST /api/verify
- Request JSON: { "key": "...", "deviceId": "..." }
- Success requires HTTP 200 and { "ok": true }.

The hosted Tịnh Bất Lực page reports its successful verification to the native bridge. The dylib independently verifies the same KEY/device pair with the Worker before releasing the host app.

## Preserved SASUKE mechanism

- Existing constructor/bootstrap and launch/foreground retries.
- Dedicated high-level authentication window that blocks the host app.
- Existing WKWebView-based authentication presentation.
- Native server-side verification before allowing the app to continue.
- Keychain storage for the remembered KEY.
- Background lifecycle handling; after 60 seconds in background, the KEY page is required again.
- Existing exported C integration symbols: `SASUKEAuthSetCompletion`, `SASUKEAuthStart`, and `SASUKEAuthStop`.

## Build

The existing workflow **Build 𝑻𝒊𝒏𝒉𝑩𝒂𝒕𝑳𝒖𝒄🪽 Dylib** runs automatically after changes to this directory are pushed to `fix/sasuke-ui-touch-ffvn-fixban`. It targets iOS 15.0+ arm64 and uploads the dylib, header, and source archive.

The dylib must be embedded and code-signed by a host app you own/control. It is not a standalone installable iOS app.

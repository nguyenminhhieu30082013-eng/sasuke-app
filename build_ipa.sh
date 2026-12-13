#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
PROJECT="$ROOT/ThreeOneOSFive.xcodeproj"
TARGET="3105"
CONFIG="Release"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "build_ipa.sh needs macOS with Xcode (iOS SDK is required)." >&2
  exit 1
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "xcodebuild not found. Install Xcode and select it with xcode-select." >&2
  exit 1
fi

rm -rf "$BUILD"
mkdir -p "$BUILD/Payload"

xcodebuild \
  -project "$PROJECT" \
  -target "$TARGET" \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  -derivedDataPath "$BUILD/DerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP="$BUILD/DerivedData/Build/Products/${CONFIG}-iphoneos/3105.app"
if [[ ! -d "$APP" ]]; then
  echo "Build finished but $APP was not found." >&2
  exit 1
fi

cp -R "$APP" "$BUILD/Payload/"
if command -v ditto >/dev/null 2>&1; then
  ditto -c -k --sequesterRsrc --keepParent "$BUILD/Payload" "$BUILD/3105-unsigned.ipa"
else
  (cd "$BUILD" && zip -qry "3105-unsigned.ipa" Payload)
fi

echo "IPA: $BUILD/3105-unsigned.ipa"

#!/usr/bin/env python3
"""Static checks for the stripped 3105 SBX tree. Runs on Linux, no Xcode needed."""
import hashlib
import os
import plistlib
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, "ThreeOneOSFive")
PROJECT = os.path.join(ROOT, "ThreeOneOSFive.xcodeproj", "project.pbxproj")
BUNDLE_ID = "com.yangjiii.3105"

# The hotd0g shim keeps the upstream exploit logic. The carrier layer adds a
# saved bookmark override plus an own-container fallback with a synthetic fp:
# identifier, used when the hardcoded Mobile Documents path is unavailable.
# 2.3.7 also replaces the full inode map with a bounded cache, guards the
# connection generation and skips repeated root scans. 2.3.9 adds the
# retrying XPC handshake, generation-scoped timeout invalidation and the
# bounded pread reader. 2.3.10 probes with resolveBookmarkData on the app's
# own folder instead of the slow getVoiceShortcuts call, adds a local-protocol
# fallback and diagnoses a signature/install bundle-id mismatch. Update these
# hashes whenever the shim moves.
SHIM_HASHES = {
    "sandbox/Hotd0gShim.m": "1d27a881c583bc00306af6806af4e5afc92a23305179301d855704b91611cea7",
    "sandbox/Hotd0gShim.h": "1d1af3aca6dced07ebab47bbbf387b52dff06bd02e8fe77eb3884e4b6ae16012",
}

required = [
    "App.swift",
    "ContentView.swift",
    "Info.plist",
    "ThreeOneOSFive-Bridging-Header.h",
    "helpers/AppIconHelper.h",
    "helpers/AppIconHelper.m",
    "helpers/ContainerStore.swift",
    "helpers/ContainerBrowserLogic.swift",
    "helpers/ContainerIdentityResolver.swift",
    "helpers/DevicePatchService.swift",
    "helpers/PatchTransaction.swift",
    "helpers/PatchProjectLibrary.swift",
    "helpers/SandboxEscape.swift",
    "helpers/SupportPolicy.swift",
    "sandbox/Hotd0gShim.h",
    "sandbox/Hotd0gShim.m",
    "sandbox/hotd0g_bridge.h",
    "sandbox/hotd0g_bridge.m",
    "exploit/wallpaper_zip.c",
    "views/AppDataBrowserView.swift",
    "views/FileBrowserView.swift",
    "views/PatchProjectsView.swift",
]

forbidden = [
    "exploit/bad_query.c",
    "exploit/bad_query.h",
    "exploit/mcm_bridge.m",
    "exploit/mcm_bridge.h",
    "helpers/KernelExploit.swift",
    "helpers/SBX.swift",
    "kexploit",
    "views/RepositoryHomeView.swift",
    "views/RepositoryMarketplaceView.swift",
    "views/RepositorySourcesView.swift",
    "views/WallpaperLabView.swift",
    "views/CleanerView.swift",
    "views/OnboardingView.swift",
    "helpers/PackageRepositoryStore.swift",
    "helpers/PackageRepositoryModels.swift",
    "helpers/WallpaperLabService.swift",
    "helpers/CleanerCatalog.swift",
    "helpers/DisplayIdentity.m",
]

errors = []
for rel in required:
    if not os.path.exists(os.path.join(APP, rel)):
        errors.append("missing required file: " + rel)
for rel in forbidden:
    path = os.path.join(APP, rel)
    if os.path.isdir(path):
        errors.append("removed component still present: " + rel)
    elif os.path.exists(path):
        errors.append("removed feature still present: " + rel)

with open(os.path.join(APP, "Info.plist"), "rb") as handle:
    info = plistlib.load(handle)
if info.get("CFBundleIdentifier") != BUNDLE_ID:
    errors.append("Info.plist bundle id is not " + BUNDLE_ID)

for rel, expected in SHIM_HASHES.items():
    with open(os.path.join(APP, rel), "rb") as handle:
        actual = hashlib.sha256(handle.read()).hexdigest()
    if actual != expected:
        errors.append("hotd0g payload changed: %s (%s)" % (rel, actual[:16]))

scheme_path = os.path.join(os.path.dirname(PROJECT), "xcshareddata", "xcschemes", "3105.xcscheme")
if not os.path.exists(scheme_path):
    errors.append("shared scheme missing: xcshareddata/xcschemes/3105.xcscheme")
else:
    scheme = open(scheme_path).read()
    if 'BlueprintIdentifier = "3105A500"' not in scheme:
        errors.append("shared scheme does not reference the 3105 target")
    if "container:ThreeOneOSFive.xcodeproj" not in scheme:
        errors.append("shared scheme does not reference ThreeOneOSFive.xcodeproj")

pbx = open(PROJECT).read()
if 'PRODUCT_BUNDLE_IDENTIFIER = "%s";' % BUNDLE_ID not in pbx:
    errors.append("project bundle id is not " + BUNDLE_ID)
if pbx.count("{") != pbx.count("}"):
    errors.append("pbxproj brace imbalance")
if "FileProvider" not in pbx:
    errors.append("FileProvider link flag missing")

refs = {}
for match in re.finditer(
    r"^\s*([0-9A-Z]+) /\* (.+?) \*/ = \{isa = PBXFileReference;[^}]*?path = ([^;]+);",
    pbx,
    re.M,
):
    refs[match.group(1)] = match.group(3).strip('"')
builds = {}
for match in re.finditer(
    r"^\s*([0-9A-Z]+) /\* (.+?) in Sources \*/ = \{isa = PBXBuildFile; fileRef = ([0-9A-Z]+);",
    pbx,
    re.M,
):
    builds[match.group(1)] = (match.group(2), match.group(3))
sources = re.search(r"3105A700 /\* Sources \*/ = \{.*?files = \((.*?)\);", pbx, re.S)
if not sources:
    errors.append("Sources build phase not found")
else:
    compiled = []
    for build_id in re.findall(r"([0-9A-Z]{8})", sources.group(1)):
        if build_id not in builds:
            errors.append("unknown build file: " + build_id)
            continue
        name, ref = builds[build_id]
        if ref not in refs:
            errors.append("missing file reference for " + name)
        compiled.append(name)
    actual = []
    for base, _dirs, files in os.walk(APP):
        for name in files:
            if name.endswith((".swift", ".m", ".c")):
                actual.append(name)
    if set(actual) != set(compiled):
        errors.append("source list mismatch: missing=%s phantom=%s" % (
            sorted(set(actual) - set(compiled)), sorted(set(compiled) - set(actual))))

text = ""
for base, _dirs, files in os.walk(APP):
    for name in files:
        if name.endswith((".swift", ".h", ".m", ".c")):
            text += open(os.path.join(base, name), errors="replace").read()
for token in ("PackageRepository", "WallpaperLab", "CleanerView", "OnboardingStore",
              "bad_query", "MCMActivateContainer", "MCMEnumerateIdentifiers",
              "kexploit_opa334", "KernelExploit"):
    if token in text:
        errors.append("removed symbol still referenced: " + token)

shim_text = open(os.path.join(APP, "sandbox/Hotd0gShim.m")).read()
for token in ("kHDConnectMaxAttempts = 3",
              "HDMarkConnectionDeadForGeneration",
              "kHDReadHardCap"):
    if token not in shim_text:
        errors.append("2.3.9 XPC/read hardening missing: " + token)

if errors:
    print("FAIL")
    for error in errors:
        print(" -", error)
    sys.exit(1)

print("OK")
print(" - shared scheme: 3105.xcscheme")
print(" - required sandbox/patch files present")
print(" - hotd0g shim carrier patch verified")
print(" - removed MCM/bad_query/kernel components absent")
print(" - removed features absent")
print(" - bundle id:", BUNDLE_ID)
print(" - compiled sources:", len(compiled))

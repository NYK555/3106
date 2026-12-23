#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PLIST="$ROOT/ThreeOneOSSix/Info.plist"
PROJECT="$ROOT/ThreeOneOSSix.xcodeproj/project.pbxproj"

# A stale AppReleaseDisplayVersion (3.1.4) used to make the update checker
# report a newer version forever. Keep the single source of truth.
if /usr/libexec/PlistBuddy -c "Print :AppReleaseDisplayVersion" "$PLIST" >/dev/null 2>&1; then
  echo "FAIL: Info.plist still contains AppReleaseDisplayVersion" >&2
  exit 1
fi

PLIST_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")
PROJECT_VERSION=$(grep -m1 "MARKETING_VERSION = " "$PROJECT" | sed -E 's/.*MARKETING_VERSION = ([^;]+);.*/\1/')
if [[ "$PLIST_VERSION" != "$PROJECT_VERSION" ]]; then
  echo "FAIL: Info.plist version $PLIST_VERSION != project $PROJECT_VERSION" >&2
  exit 1
fi

PLIST_BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")
PROJECT_BUILD=$(grep -m1 "CURRENT_PROJECT_VERSION = " "$PROJECT" | sed -E 's/.*CURRENT_PROJECT_VERSION = ([^;]+);.*/\1/')
if [[ "$PLIST_BUILD" != "$PROJECT_BUILD" ]]; then
  echo "FAIL: Info.plist build $PLIST_BUILD != project $PROJECT_BUILD" >&2
  exit 1
fi

# update.json is what installed apps read for update checks; a release that
# bumps Info.plist but forgets the manifest silently serves a stale version.
MANIFEST="$ROOT/update.json"
MANIFEST_VERSION=$(grep -o '"version"[[:space:]]*:[[:space:]]*"[^"]*"' "$MANIFEST" | head -1 | sed -E 's/.*"([^"]*)"$/\1/')
MANIFEST_BUILD=$(grep -o '"build"[[:space:]]*:[[:space:]]*[0-9][0-9]*' "$MANIFEST" | head -1 | sed -E 's/[^0-9]*([0-9]+)$/\1/')
if [[ "$MANIFEST_VERSION" != "$PLIST_VERSION" ]]; then
  echo "FAIL: update.json version $MANIFEST_VERSION != Info.plist $PLIST_VERSION" >&2
  exit 1
fi
if [[ "$MANIFEST_BUILD" != "$PLIST_BUILD" ]]; then
  echo "FAIL: update.json build $MANIFEST_BUILD != Info.plist $PLIST_BUILD" >&2
  exit 1
fi

# Localization keys must be identical across the three language bundles;
# a missing key renders the raw key string in the UI.
"$ROOT/Tests/check_strings_alignment.sh"

# Issue #3 regression: a bare `Set.contains` function reference passed to
# allSatisfy can resolve to a different overload under whole-module -O.
if rg -n '\.allSatisfy\([A-Za-z0-9_.]+\.contains\)' "$ROOT/ThreeOneOSSix" --glob '*.swift' >/dev/null; then
  echo "FAIL: bare contains function reference remains (issue #3)" >&2
  exit 1
fi

# iOS 27 grant-chain hardening guardrails (spec 02-00-ios27-grant-hardening):
# grep-level assertions that lstat/probe/flags/retry hardening stays in place.
bash "$ROOT/Tests/run_sandbox_static_tests.sh"

# pe_v2 (A18 path) guardrails. Zone trimming is a reaction to pages returning to
# the free list, and the 3.2.20 device log (iPhone17,1 / iOS 18.5.0) shows the
# first "waiting for zone trimming" line followed by a panic. A round that runs
# out of sockets ends instead of sleeping through that window, and a page is
# released only after the IOSurface pinning it is gone.
KERNEL="$ROOT/ThreeOneOSSix/kexploit/kexploit_opa334.m"
for needle in \
  'pagesFreedThisRound' \
  'pe_v2_release_wired_pages(unsigned *freed)' \
  'if (socketPortsCount >= maxSocketsCount)' \
  'if (socketPorts.count == 0)' \
  'pe_v2_cleanup();' \
  'if (corruptResult == FAIL_OOB_RETRY_EXHAUSTED)' \
  '#define KRW_ZONE_TRIM_WAIT_LIMIT'; do
  if ! grep -qF -- "$needle" "$KERNEL"; then
    echo "FAIL: pe_v2 guardrail missing: $needle" >&2
    exit 1
  fi
done

# Sleeping through the kernel's reclaim window is the regression this guards.
if grep -qF -- 'sleep(20)' "$KERNEL"; then
  echo "FAIL: pe_v2 still sleeps waiting for zone trimming" >&2
  exit 1
fi

# A round that runs out of sockets must END the round, not the whole chain.
# FAILURE() is a longjmp to kexploit_opa334(); using it here is what made 3.2.21
# abort on "round 1" and never try rounds 2-10.
QUOTA_BLOCK=$(awk '/if \(socketPortsCount >= maxSocketsCount\)/,/^                }$/' "$KERNEL")
if [ -z "$QUOTA_BLOCK" ]; then
  echo "FAIL: socket quota block not found" >&2
  exit 1
fi
# Strip comment lines before asserting: the block's own explanatory text names
# FAILURE(), and matching that would fail the guard for the wrong reason.
QUOTA_CODE=$(printf '%s\n' "$QUOTA_BLOCK" | grep -v '^[[:space:]]*//')
if ! printf '%s\n' "$QUOTA_CODE" | grep -qF -- 'break;'; then
  echo "FAIL: an exhausted socket quota must break out of the round, not abort the chain" >&2
  exit 1
fi
if printf '%s\n' "$QUOTA_CODE" | grep -qF -- 'FAILURE('; then
  echo "FAIL: socket quota block still longjmps out of the whole chain" >&2
  exit 1
fi
# FAIL_ZONE_TRIM_EXHAUSTED may stay in the error-code table, but pe_v2 must not
# return it: that is the exact call that tore down the chain.
if grep -qF -- 'FAILURE(FAIL_ZONE_TRIM_EXHAUSTED)' "$KERNEL"; then
  echo "FAIL: pe_v2 still aborts the chain with -93" >&2
  exit 1
fi

swiftc -O \
  "$ROOT/ThreeOneOSSix/helpers/SupportPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/GrantRetry.swift" \
  "$ROOT/ThreeOneOSSix/helpers/LaunchServicesStore.swift" \
  "$ROOT/ThreeOneOSSix/helpers/ContainerBrowserLogic.swift" \
  "$ROOT/ThreeOneOSSix/helpers/FileBrowserMetadata.swift" \
  "$ROOT/ThreeOneOSSix/helpers/CleanerCatalog.swift" \
  "$ROOT/ThreeOneOSSix/helpers/CleanerSafetyPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/CleanerHistory.swift" \
  "$ROOT/ThreeOneOSSix/helpers/ActivityHistory.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AltStoreSourceAdapter.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AppVersionComparison.swift" \
  "$ROOT/ThreeOneOSSix/helpers/PackageRepositoryModels.swift" \
  "$ROOT/ThreeOneOSSix/helpers/PatchProjectModels.swift" \
  "$ROOT/ThreeOneOSSix/helpers/BackupCenter.swift" \
  "$ROOT/ThreeOneOSSix/helpers/Pathleak.swift" \
  "$ROOT/ThreeOneOSSix/helpers/WallpaperLabModels.swift" \
  "$ROOT/ThreeOneOSSix/helpers/TaskCancellation.swift" \
  "$ROOT/ThreeOneOSSix/helpers/TempSpaceRegistry.swift" \
  "$ROOT/ThreeOneOSSix/helpers/TextPagination.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AppUpdateChecker.swift" \
  "$ROOT/ThreeOneOSSix/helpers/IdentityComparator.swift" \
  "$ROOT/ThreeOneOSSix/helpers/GestaltValueParser.swift" \
  "$ROOT/ThreeOneOSSix/helpers/GestaltPlistMerge.swift" \
  "$ROOT/ThreeOneOSSix/helpers/BackupMetadataPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/GestaltEditPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/IOSurfaceUAFProbe.swift" \
  "$ROOT/ThreeOneOSSix/helpers/NotificationSoundPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/LanguageResolver.swift" \
  "$ROOT/ThreeOneOSSix/helpers/OnboardingStore.swift" \
  "$ROOT/ThreeOneOSSix/helpers/SQLiteSidecarPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/PlistDatePolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/PermissionPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AdLockCatalog.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AdLockPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AdLockStore.swift" \
  "$ROOT/ThreeOneOSSix/helpers/AdLockSentinel.swift" \
  "$ROOT/ThreeOneOSSix/helpers/BatteryNativeInfoPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/DeviceCPU.swift" \
  "$ROOT/ThreeOneOSSix/helpers/JailbreakDetector.swift" \
  "$ROOT/ThreeOneOSSix/helpers/RegionKeyPolicy.swift" \
  "$ROOT/ThreeOneOSSix/helpers/RegionTargets.swift" \
  "$ROOT/ThreeOneOSSix/helpers/WiFiSharePolicy.swift" \
  "$ROOT/Tests/main.swift" \
  -o "$TMP/policy-tests"

"$TMP/policy-tests"
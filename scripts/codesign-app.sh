#!/usr/bin/env bash
#
# Sign a built WolfWave.app inside-out with the Developer ID identity.
#
# Never use --deep. --deep re-signs nested bundles but attaches NO per-bundle
# entitlements, which strips a sandboxed helper's grant (Sparkle's updater apps,
# or a future .xpc that needs network.server). We sign the deepest nested code
# first, then the outer app, so each bundle's seal stays valid.
#
# Env:
#   SIGN_IDENTITY             codesign identity (default "Developer ID Application")
#   PROVISIONING_PROFILE_B64  optional base64 Developer ID provisioning profile
#                             with the iCloud capability. When set, it is embedded
#                             and the iCloud KVS entitlement is added so
#                             "Sync with iCloud" works in the shipped build.
#                             Unset: no profile, no iCloud key, sync stays inert.
#
# Usage: scripts/codesign-app.sh <app-bundle> [entitlements-plist]

set -euo pipefail

app_path="${1:?usage: codesign-app.sh <app-bundle> [entitlements-plist]}"
entitlements="${2:-apps/native/WolfWave/WolfWave.entitlements}"
identity="${SIGN_IDENTITY:-Developer ID Application}"

if [ ! -d "$app_path" ]; then
  echo "::error::App bundle not found at $app_path" >&2
  exit 1
fi
if [ ! -f "$entitlements" ]; then
  echo "::error::Entitlements file not found at $entitlements" >&2
  exit 1
fi

# 0. Optional iCloud: embed the profile and extend the entitlements. The key is
#    not in the committed plist because Xcode refuses to build a target that
#    carries it without a matching profile, which would break every local and
#    CI build that has none.
if [ -n "${PROVISIONING_PROFILE_B64:-}" ]; then
  profile="$(mktemp -t wolfwave-profile).provisionprofile"
  echo "$PROVISIONING_PROFILE_B64" | base64 --decode > "$profile"
  team_id="$(security cms -D -i "$profile" | plutil -extract TeamIdentifier.0 raw -)"
  cp "$profile" "$app_path/Contents/embedded.provisionprofile"
  icloud_entitlements="$(mktemp -t wolfwave-entitlements).plist"
  cp "$entitlements" "$icloud_entitlements"
  /usr/libexec/PlistBuddy -c \
    "Add :com.apple.developer.ubiquity-kvstore-identifier string ${team_id}.com.mrdemonwolf.wolfwave" \
    "$icloud_entitlements"
  entitlements="$icloud_entitlements"
  echo "Embedded provisioning profile (team $team_id) and enabled iCloud KVS entitlement"
fi

# 1. Nested code (frameworks, XPC services, helper apps, dylibs), deepest path
#    first. --preserve-metadata=entitlements keeps each bundle's own
#    entitlements from the xcodebuild signature instead of dropping them.
#
#    "Autoupdate" is Sparkle's bare, extension-less helper tool
#    (Sparkle.framework/Versions/B/Autoupdate). The name globs miss it, so it
#    kept xcodebuild's ad-hoc signature (no Developer ID, no secure timestamp)
#    and was the sole binary failing notarization (statusCode 4000). Match it by
#    name; -type f skips the framework's Autoupdate symlink so the real Mach-O
#    signs exactly once.
find "$app_path/Contents" \
  \( -type d \( -name "*.framework" -o -name "*.xpc" -o -name "*.app" \) \
     -o -type f \( -name "*.dylib" -o -name "Autoupdate" \) \) \
  -print0 \
  | while IFS= read -r -d '' nested; do
      printf '%s\t%s\0' "$(printf '%s' "$nested" | tr -cd '/' | wc -c)" "$nested"
    done \
  | sort -z -rn -k1,1 \
  | while IFS=$'\t' read -r -d '' _depth nested; do
      echo "Signing nested: $nested"
      codesign --force --options runtime --timestamp \
        --preserve-metadata=entitlements,flags,runtime \
        --sign "$identity" "$nested"
    done

# 2. Outer app bundle WITH its entitlements (no --deep).
codesign --force --options runtime --timestamp \
  --entitlements "$entitlements" \
  --sign "$identity" "$app_path"

# 3. Verify the whole tree, strictly.
codesign --verify --deep --strict --verbose=2 "$app_path"
# The final Developer ID signature replaces Xcode's entitlement payload.
if ! signed_entitlements=$(codesign -d --xml --entitlements - "$app_path" 2>/dev/null); then
  signed_entitlements=$(codesign -d --entitlements :- "$app_path")
fi
for key in com.apple.security.app-sandbox com.apple.security.network.client com.apple.security.network.server; do
  value=$(printf '%s' "$signed_entitlements" | plutil -extract "${key//./\\.}" raw - 2>/dev/null) || value=
  if [ "$value" != "true" ]; then
    echo "::error::Final app signature is missing $key" >&2
    exit 1
  fi
done

# Prints the first few string items of the array at <keypath> in the plist
# text <plist>, one per line and sorted. Reading a few past the expected count
# lets a caller notice an extra item. Prints nothing when the key is absent.
plist_array_items() {
  local plist="$1" keypath="$2" i
  for i in 0 1 2 3; do
    printf '%s' "$plist" | plutil -extract "$keypath.$i" raw - 2>/dev/null || true
    echo
  done | sed '/^$/d' | sort
}

# Sparkle's sandboxed installer talks to its launcher and status services over
# the global Mach names "<bundle id>-spks" and "<bundle id>-spki". If the
# signed list drifts from the bundle id, notarization still passes but in-app
# updates silently fail on users' Macs, so require exactly those two names.
bundle_id=$(plutil -extract CFBundleIdentifier raw "$app_path/Contents/Info.plist")
mach_key="com.apple.security.temporary-exception.mach-lookup.global-name"
mach_names=$(plist_array_items "$signed_entitlements" "${mach_key//./\\.}" | tr '\n' ' ')
if [ "$mach_names" != "$bundle_id-spki $bundle_id-spks " ]; then
  echo "::error::Final app signature mach-lookup names are '${mach_names% }';" \
    "expected exactly $bundle_id-spks and $bundle_id-spki" >&2
  exit 1
fi

# The container migration manifest moves 2.1.0's unsandboxed data into the
# sandbox container on first launch. It ships only in Release (a build phase
# copies it), and every caller of this script signs a Release build, so a
# missing or altered manifest here means upgrading users would start empty.
migration="$app_path/Contents/Resources/container-migration.plist"
if [ ! -f "$migration" ]; then
  echo "::error::Release bundle is missing Contents/Resources/container-migration.plist" >&2
  exit 1
fi
# Single quotes on purpose: these are macOS migration macros, not shell vars.
# shellcheck disable=SC2016
expected_moves='${ApplicationSupport}/WolfWave ${Library}/Preferences/${BundleId}.plist '
moves=$(plist_array_items "$(cat "$migration")" Move | tr '\n' ' ')
if [ "$moves" != "$expected_moves" ]; then
  echo "::error::container-migration.plist Move list is '${moves% }', expected '${expected_moves% }'" >&2
  exit 1
fi

# Settings > Stream Deck > Install Plugin opens this file. It is gitignored
# build output, so a workflow that skipped packing it would ship a dead step.
if [ ! -s "$app_path/Contents/Resources/WolfWave.streamDeckPlugin" ]; then
  echo "::error::Release bundle is missing Contents/Resources/WolfWave.streamDeckPlugin (run 'make streamdeck-plugin')" >&2
  exit 1
fi

# Deliberately NOT checked: keychain-access-groups still holds the literal
# "$(AppIdentifierPrefix)com.mrdemonwolf.wolfwave" because this script signs
# with the raw entitlements file. The owner is leaving that entitlement as is
# until a manual 2.1.0 -> 2.2.0 upgrade test shows which keychain store
# existing users' tokens live in; changing it first could strand their tokens.
echo "App signed inside-out with App Sandbox: $app_path"

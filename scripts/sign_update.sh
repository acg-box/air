#!/bin/bash
# Sign a checked local build or verify a staged update without touching the installed app.
set -euo pipefail
cd "$(dirname "$0")/.."

app="$PWD/build/release/Air.app"
installed="/Applications/Air.app"
requirements() {
  /usr/bin/codesign --display -r- "$1" 2>&1 | sed -n 's/^designated => //p'
}

case "$#" in
  0)
    : "${AIR_SIGN_IDENTITY:?Select a Developer ID Application certificate.}"
    [[ "$AIR_SIGN_IDENTITY" != "-" && ! -L "$app" ]]
    /usr/bin/codesign --verify --deep --strict -R='identifier "box.acg.air"' "$app"
    keychain=()
    if [[ -n "${AIR_SIGN_KEYCHAIN:-}" ]]; then keychain+=(--keychain "$AIR_SIGN_KEYCHAIN"); fi
    /usr/bin/codesign --force --sign "$AIR_SIGN_IDENTITY" ${keychain[@]+"${keychain[@]}"} \
      --options runtime --timestamp --entitlements apps/mac/Resources/Air.entitlements "$app"
    ;;
  2)
    [[ "$1" == --verify ]] || exit 2
    app=$2
    ;;
  *) echo "Usage: scripts/sign_update.sh [--verify Air.app]" >&2; exit 2 ;;
esac

policy='identifier "box.acg.air" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
/usr/bin/codesign --verify --deep --strict -R="$policy" "$app"
details=$(/usr/bin/codesign --display --verbose=2 "$app" 2>&1)
grep -q '^Timestamp=' <<<"$details"
grep -q 'flags=.*runtime' <<<"$details"
if [[ -d "$installed" ]]; then
  /usr/bin/codesign --verify --deep --strict -R='identifier "box.acg.air"' "$installed"
  previous=$(/usr/bin/codesign --display --verbose=2 "$installed" 2>&1)
  if ! grep -q '^Signature=adhoc$' <<<"$previous"; then
    # macOS uses this requirement to recognize the app after an update.
    old=$(requirements "$installed")
    new=$(requirements "$app")
    [[ -n "$old" && -n "$new" ]]
    /usr/bin/codesign --verify --strict -R="$old" "$app"
    /usr/bin/codesign --verify --strict -R="$new" "$installed"
  fi
fi
echo "Verified the Developer ID signature and update identity."

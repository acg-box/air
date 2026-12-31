#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
mode="${1:-run}"
profile=debug
args=()
flags=()
case "$mode" in
  --release)
    profile=release
    args+=(--release)
    flags+=(-O -whole-module-optimization -file-prefix-map "$root=." -Xlinker -dead_strip)
    # Keep local checkout and dependency paths out of the distributed binary.
    separator=$'\x1f'
    if [[ -z "${CARGO_ENCODED_RUSTFLAGS:-}" && -n "${RUSTFLAGS:-}" ]]; then
      CARGO_ENCODED_RUSTFLAGS="${RUSTFLAGS// /$separator}"
    fi
    export CARGO_ENCODED_RUSTFLAGS="${CARGO_ENCODED_RUSTFLAGS:+$CARGO_ENCODED_RUSTFLAGS$separator}--remap-path-prefix=$HOME=~$separator--remap-path-prefix=$root=."
    ;;
  --test) flags+=(-D AIR_TESTS) ;;
  --build|run|--verify|--debug|--logs|--telemetry) ;;
  *) echo 'Usage: scripts/build_and_run.sh [--build|--test|--release|--verify|--debug|--logs|--telemetry]' >&2; exit 2 ;;
esac

export MACOSX_DEPLOYMENT_TARGET=26.0
build="$root/build/$profile"
app="$build/Air.app"
binary="$app/Contents/MacOS/Air"
src="$root/apps/mac"
mkdir -p "$build"
cargo build --locked --package air-core ${args[@]+"${args[@]}"}
target="$(cargo metadata --format-version 1 --no-deps | /usr/bin/plutil -extract target_directory raw -o - -)"
sources=("$src"/{Host,Interface,Actions,Audio,Catalog,Clipboard,Hotkeys,Settings}/*.swift)
compile() {
  xcrun swiftc -j 4 -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macos$MACOSX_DEPLOYMENT_TARGET" \
    -import-objc-header "$src/Host/Air.h" -module-name Air -framework Network \
    ${flags[@]+"${flags[@]}"} "${sources[@]}" "$target/$profile/libair_core.a" "$@"
}
compile_languages() {
  mkdir -p "$1"
  local catalog
  for catalog in "$src/Resources/"*.xcstrings; do
    xcrun xcstringstool compile "$catalog" --output-directory "$1" --serialization-format binary
  done
}
if [[ "$mode" == --test ]]; then
  compile_languages "$build/AirLanguages.bundle"
  compile "$src"/Tests/*.swift -o "$build/AirTests"
  AIR_TEST_RESOURCES="$build/AirLanguages.bundle" "$build/AirTests"
  exit
fi
is_our_app() {
  [[ "$(ps -o comm= -p "$1" || true)" == "$binary" ]]
}
if [[ "$mode" != --build && "$mode" != --release ]]; then
  # Only stop a previous development instance from this checkout.
  for pid in $(pgrep -x Air || true); do
    if is_our_app "$pid"; then kill -TERM "$pid"; fi
  done
fi
mkdir -p "$app/Contents/"{MacOS,Resources}
compile_languages "$app/Contents/Resources"
cp "$src/Resources/Info.plist" "$app/Contents/Info.plist"
cp "$src/Resources/"{AirMenuTemplate.svg,Notices.txt} "$root/LICENSE" "$app/Contents/Resources/"
xcrun actool --compile "$app/Contents/Resources" --app-icon Air --platform macosx \
  --target-device mac --minimum-deployment-target "$MACOSX_DEPLOYMENT_TARGET" \
  --output-partial-info-plist "$build/icon.plist" "$src/Resources/Air.icon"
compile -o "$build/Air"
if [[ "$profile" == release ]]; then xcrun strip -S -x "$build/Air"; fi
mv "$build/Air" "$binary"
codesign --force --sign "${AIR_SIGN_IDENTITY:--}" --options runtime \
  --entitlements "$src/Resources/Air.entitlements" "$app"
codesign --verify --strict "$app"
echo "$app"
case "$mode" in
  --build|--release) ;;
  --debug) lldb -- "$binary" ;;
  --logs|--telemetry) open "$app"; /usr/bin/log stream --info --style compact --predicate 'process == "Air"' ;;
  --verify)
    open "$app"
    for _ in {1..20}; do
      sleep 0.25
      for pid in $(pgrep -x Air || true); do
        if is_our_app "$pid"; then
          sleep 1
          if is_our_app "$pid"; then exit 0; fi
        fi
      done
    done
    echo "Air did not stay open at $binary." >&2
    exit 1
    ;;
  run) open "$app" ;;
esac

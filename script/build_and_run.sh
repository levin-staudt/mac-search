#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
product="mac-search"
bundle="$PWD/dist/Mac Search.app"
config="${CONFIGURATION:-release}"
case "$mode" in
    --debug) config=debug ;;
    --package) config=release; bundle="$PWD/.build/distribution/Mac Search.app" ;;
    run|--verify|--logs|--telemetry|--build) ;;
    *) echo "usage: $0 [--build|--debug|--verify|--logs|--telemetry|--package]" >&2; exit 2 ;;
esac
contents="$bundle/Contents"
binary="$contents/MacOS/$product"
# Never stop an installed copy when building a release.
if [[ "$mode" != --package && "$mode" != --build ]]; then
    for pid in $(pgrep -x "$product" || true); do
        if [[ "$(ps -ww -p "$pid" -o comm=)" == "$binary" ]]; then kill "$pid"; fi
    done
fi
mkdir -p "$contents/MacOS" "$contents/Resources"
if [[ "$mode" == --package ]]; then
    binaries=()
    for arch in arm64 x86_64; do
        args=(-c release --arch "$arch" --scratch-path ".build/release-$arch")
        swift build "${args[@]}" --product "$product"
        binaries+=("$(swift build "${args[@]}" --show-bin-path)/$product")
    done
    lipo -create "${binaries[@]}" -output "$binary"
    for arch in arm64 x86_64; do lipo "$binary" -verify_arch "$arch"; done
else
    swift build -c "$config" --product "$product"
    cp "$(swift build -c "$config" --show-bin-path)/$product" "$binary"
fi
cp Resources/Info.plist "$contents/"
cp Resources/UpdatePublicKey.txt "$contents/Resources/"
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$contents/Resources" \
    --app-icon AppIcon --output-partial-info-plist "$PWD/.build/icon-$config.plist" \
    --platform macosx --minimum-deployment-target 14.0 --target-device mac \
    --output-format human-readable-text
codesign --force --options runtime --entitlements Resources/MacSearch.entitlements --sign "${CODE_SIGN_IDENTITY:--}" "$bundle"
codesign --verify --deep --strict --all-architectures "$bundle"
case "$mode" in
    --debug) exec lldb -- "$binary" ;;
    --build|--package) exit 0 ;;
    *) /usr/bin/open -n "$bundle" ;;
esac
case "$mode" in
    --verify) sleep 1; pgrep -x "$product" ;;
    --logs) /usr/bin/log stream --info --style compact --predicate "process == \"$product\"" ;;
    --telemetry) /usr/bin/log stream --info --style compact --predicate 'subsystem == "local.levin.mac-search"' ;;
esac

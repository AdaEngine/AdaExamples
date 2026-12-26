#!/usr/bin/env bash
# Build the sample with AdaEngine's SwiftPM web exporter on Linux or WSL.
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
scratch="${ZERG_WEB_SCRATCH:-$project/.local/web}"
sdk="${SWIFT_WASM_SDK:-swift-6.3.2-RELEASE_wasm}"
mkdir -p "$scratch"
scratch="$(cd "$scratch" && pwd)"
output="${1:-$scratch/play}"
export ADAENGINE_WEB_EXPORT=1 BUILD_WASM=1

# Give SwiftPM a local dependency so it can resolve Gravity and StudioCore.
if [[ -z "${ADAENGINE_PACKAGE_PATH:-}" ]]; then
    revision="$(sed -nE 's/^let engineRevision = "([0-9a-f]{40})".*/\1/p' "$project/Package.swift")"
    [[ -n "$revision" ]] || { echo "Missing AdaEngine revision" >&2; exit 1; }
    export ADAENGINE_PACKAGE_PATH="$scratch/sdk/$revision/AdaEngine"
    if [[ ! -d "$ADAENGINE_PACKAGE_PATH/.git" ]]; then
        git init --quiet "$ADAENGINE_PACKAGE_PATH"
        git -C "$ADAENGINE_PACKAGE_PATH" fetch --no-tags --depth=1 https://github.com/AdaEngine/Ada.git "$revision"
        git -C "$ADAENGINE_PACKAGE_PATH" checkout --quiet --detach FETCH_HEAD
    fi
    [[ "$(git -C "$ADAENGINE_PACKAGE_PATH" rev-parse HEAD)" == "$revision" ]] ||
        { echo "Cached engine revision changed" >&2; exit 1; }
fi

# Keep web dependency resolution separate from the sample's Windows pins.
# Stage only the code on the Linux filesystem. package.py reads Assets once.
mkdir -p "$scratch/ZergRush"
rsync -a "$project/Package.swift" "$project/Sources" "$scratch/ZergRush/"
(
    cd "$scratch/ZergRush"
    swift package --disable-sandbox --scratch-path "$scratch/cache/host" \
        --allow-writing-to-package-directory --allow-network-connections all \
        export-web --product ZergRush --output "$scratch/site" \
        --scratch-path "$scratch/cache/wasm" --swift-sdk "$sdk" --release
)
python3 "$project/Web/package.py" "$scratch/site" "$output" "${@:2}"

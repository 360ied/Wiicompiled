#!/usr/bin/env bash
# NixOS wrapper around Launcher/local-build.sh: translate + compile the game from the
# main.dol/StaticR.rel in Assets/ into ./dist. Run inside `nix develop`.
#
# Extra arguments are forwarded, e.g.:
#   nix/build.sh --profile retro-rewind --retro-rewind-package-dir ~/RetroRewind6 --skip-retro-wfc-payload
#   nix/build.sh --parallel 4 --force-clean-build
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=$(cd "$script_dir/.." && pwd)
output_dir="$workspace/dist"

args=()
have_parallel=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --output-dir) output_dir=$2; shift 2 ;;
        --parallel) have_parallel=1; args+=("$1" "$2"); shift 2 ;;
        *) args+=("$1"); shift ;;
    esac
done

for tool in dotnet cmake ninja clang clang++; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "build.sh: '$tool' is not on PATH - run this inside 'nix develop'." >&2
        exit 1
    }
done
[[ -f "$workspace/Assets/main.dol" && -f "$workspace/Assets/StaticR.rel" ]] || {
    echo "build.sh: Assets/main.dol and/or Assets/StaticR.rel are missing." >&2
    echo "           Run: nix/extract-disc.sh <your disc image>" >&2
    exit 1
}

# 7 GiB of RAM cannot feed 8 concurrent translated-TU compiles; local-build.sh's own
# memory-derived default already caps that, so only override when asked.
"$workspace/Launcher/local-build.sh" \
    --workspace "$workspace" \
    --output-dir "$output_dir" \
    --cc clang --cxx clang++ \
    --cmake cmake --ninja ninja --dotnet dotnet \
    "${args[@]}"

# Bundles the shared objects aurora built inside the CMake tree (zlib-ng) next to the
# product, so ./dist keeps working if native-build/ is ever deleted or moved.
"$script_dir/publish-rpath.sh" "$output_dir"

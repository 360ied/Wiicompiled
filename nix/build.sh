#!/usr/bin/env bash
# Translate + compile into ./dist, driving the project's own build script.
#
#   ./nix/build.sh                                  # base game -> dist/WiiCompiled
#   ./nix/build.sh --profile retro-rewind \
#       --retro-rewind-package-dir ~/.local/share/dolphin-emu/Load/Riivolution/WheelWizard/RetroRewind6 \
#       --retro-wfc-offline-dir "$PWD/PulsarPacks/retro-wfc"   # -> dist/RetroRewind
#
# Any other flag is forwarded to Launcher/local-build.sh.
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=$(cd "$script_dir/.." && pwd)
output_dir="$workspace/dist"

args=()
profile=base
retro_root=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --output-dir) output_dir=$2; shift 2 ;;
        --profile) profile=$2; args+=("$1" "$2"); shift 2 ;;
        --retro-rewind-package-dir) retro_root=$2; args+=("$1" "$2"); shift 2 ;;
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
    echo "           Run: ./nix/extract-disc.sh <your disc image>" >&2
    exit 1
}

"$workspace/Launcher/local-build.sh" \
    --workspace "$workspace" \
    --output-dir "$output_dir" \
    --cc clang --cxx clang++ \
    --cmake cmake --ninja ninja --dotnet dotnet \
    "${args[@]}"

# The Retro Rewind product needs [paths] retro_rewind_root at runtime for its file
# overlays, and the pack normally lives outside this workspace; record what was built.
if [[ "$profile" == "retro-rewind" || "$profile" == "both" ]]; then
    [[ -n "$retro_root" ]] || retro_root=$workspace/PulsarPacks/completed/RetroRewind/RetroRewind6
    [[ -d "$retro_root" ]] || { echo "build.sh: Retro Rewind pack not found: $retro_root" >&2; exit 1; }
    retro_root=$(cd "$retro_root" && pwd)
    printf '%s\n' "$retro_root" > "$output_dir/.retro-rewind-root"
    echo "Recorded Retro Rewind overlay root: $retro_root"
fi

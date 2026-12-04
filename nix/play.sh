#!/usr/bin/env bash
# Launch a locally built WiiCompiled. The binary and its runtime assets (dsp_coef.bin,
# cacert.pem, wii_bootstrap/) live together in ./dist, so it must run from that directory.
#
# Requires the dev shell environment (LD_LIBRARY_PATH for SDL3's X11/Wayland/audio deps,
# libvulkan.so.1 and VK_ICD_FILENAMES for the Mesa driver), which shellHook sets up:
#   nix develop --command nix/play.sh
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=$(cd "$script_dir/.." && pwd)
dist="$workspace/dist"

product=${WIICOMPILED_PRODUCT:-WiiCompiled}
[[ $# -gt 0 && ( "$1" == "WiiCompiled" || "$1" == "RetroRewind" ) ]] && { product=$1; shift; }

exe="$dist/$product"
[[ -x "$exe" ]] || {
    echo "play.sh: $exe not found. Build it first: nix/build.sh" >&2
    exit 1
}

# The runtime streams game data from the extracted disc filesystem; without it the
# game stops with "[dvd] ERROR: No DVD root is configured". Point Config.toml at the
# tree nix/extract-disc.sh produced, but only when the user has not set one already.
data_dir="$workspace/Assets/DATA"
config="${XDG_DATA_HOME:-$HOME/.local/share}/WiiCompiled/Config.toml"
if [[ -d "$data_dir/files" && -f "$config" ]] && ! grep -qE '^[[:space:]]*dvd_root[[:space:]]*=' "$config"; then
    tmp=$(mktemp)
    awk -v path="$data_dir" '
        /^\[paths\]/ { inpaths = 1; print; next }
        /^\[/ {
            if (inpaths && !done) { print "dvd_root = \"" path "\""; done = 1 }
            inpaths = 0
        }
        { print }
        END { if (inpaths && !done) print "dvd_root = \"" path "\"" }
    ' "$config" > "$tmp"
    mv "$tmp" "$config"
    echo "Set [paths] dvd_root = \"$data_dir\" in $config"
fi

export SDL_AUDIODRIVER=${SDL_AUDIODRIVER:-pipewire}
echo "Launching $product (config and logs: ${XDG_DATA_HOME:-$HOME/.local/share}/WiiCompiled)"
cd "$dist"
exec "./$product" "$@"

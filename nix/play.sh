#!/usr/bin/env bash
# Launch a product built into ./dist. Run inside `nix develop` (the shell exports
# LD_LIBRARY_PATH and VK_ICD_FILENAMES):
#
#   ./nix/play.sh            # base game
#   ./nix/play.sh RetroRewind
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=$(cd "$script_dir/.." && pwd)
dist="$workspace/dist"

product=${WIICOMPILED_PRODUCT:-WiiCompiled}
[[ $# -gt 0 && ( "$1" == "WiiCompiled" || "$1" == "RetroRewind" ) ]] && { product=$1; shift; }

[[ -x "$dist/$product" ]] || {
    echo "play.sh: $dist/$product not found. Build it first: ./nix/build.sh" >&2
    exit 1
}

config="${XDG_DATA_HOME:-$HOME/.local/share}/WiiCompiled/Config.toml"

# set_path_key <key> <value>: add a key to [paths] unless one is already set.
set_path_key() {
    local key=$1 value=$2
    [[ -f "$config" ]] || return 0
    grep -qE "^[[:space:]]*$key[[:space:]]*=" "$config" && return 0
    local tmp; tmp=$(mktemp)
    awk -v key="$key" -v path="$value" '
        /^\[paths\]/ { inpaths = 1; print; next }
        /^\[/ {
            if (inpaths && !done) { print key " = \"" path "\""; done = 1 }
            inpaths = 0
        }
        { print }
        END { if (inpaths && !done) print key " = \"" path "\"" }
    ' "$config" > "$tmp"
    mv "$tmp" "$config"
    echo "Set [paths] $key = \"$value\" in $config"
}

# The runtime streams game data from the extracted disc; without it the game stops
# with "[dvd] ERROR: No DVD root is configured" before the title screen.
[[ -d "$workspace/Assets/DATA/files" ]] && set_path_key dvd_root "$workspace/Assets/DATA"

# Retro Rewind overlays its ~6k file replacements from the pack the build recorded.
if [[ "$product" == "RetroRewind" && -f "$dist/.retro-rewind-root" ]]; then
    set_path_key retro_rewind_root "$(cat "$dist/.retro-rewind-root")"
fi

export SDL_AUDIODRIVER=${SDL_AUDIODRIVER:-pipewire}
# SDL3 prefers X11 when both are available; on a Wayland session run as a native client.
if [[ -n "${WAYLAND_DISPLAY:-}" && -z "${SDL_VIDEODRIVER:-}" ]]; then
    export SDL_VIDEODRIVER=wayland
fi

cd "$dist"
exec "./$product" "$@"

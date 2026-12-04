#!/usr/bin/env bash
# Extract your own Mario Kart Wii disc image into Assets/, which is what
# Launcher/local-build.sh expects and what the runtime streams game data from:
#
#   Assets/main.dol, Assets/StaticR.rel   translated into the executable
#   Assets/DATA/                          pointed at by [paths] dvd_root
#
# Prefers `nodtool` (what the official installer uses), falls back to a
# `dolphin-tool` from PATH (nixpkgs dolphin-emu). Run inside `nix develop`.
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=$(cd "$script_dir/.." && pwd)
assets="$workspace/Assets"

die() { echo "extract-disc.sh: error: $*" >&2; exit 1; }

[[ $# -eq 1 ]] || die "usage: nix/extract-disc.sh <disc.iso|disc.wbfs|disc.rvz|disc.gcz|disc.ciso|disc.wia>"
disc=$1
[[ -f "$disc" ]] || die "disc image not found: $disc"
disc=$(cd "$(dirname "$disc")" && pwd)/$(basename "$disc")
mkdir -p "$assets"

have_dol=0; have_rel=0; have_data=0
[[ -f "$assets/main.dol" ]] && have_dol=1
[[ -f "$assets/StaticR.rel" ]] && have_rel=1
[[ -d "$assets/DATA/files" && -d "$assets/DATA/sys" ]] && have_data=1
if (( have_dol && have_rel && have_data )); then
    echo "Assets/main.dol, Assets/StaticR.rel and Assets/DATA already exist; nothing to do."
    exit 0
fi

staging=$(mktemp -d "$assets/.extract-XXXXXX")
trap 'rm -rf "$staging"' EXIT

if command -v nodtool >/dev/null 2>&1; then
    echo "Extracting with nodtool ..."
    nodtool extract --allow-dolphin-fst --output "$staging/DATA" "$disc" >/dev/null
elif command -v dolphin-tool >/dev/null 2>&1; then
    echo "Extracting with dolphin-tool ..."
    dolphin-tool extract -i "$disc" -o "$staging" >/dev/null
else
    die "neither nodtool nor dolphin-tool found. Use: nix shell nixpkgs#dolphin-emu -c bash $0 $disc"
fi

# The two tools nest the partition differently; locate the files instead of assuming.
dol=$(find "$staging" -type f -name main.dol -print -quit)
rel=$(find "$staging" -type f -name StaticR.rel -print -quit)
data=$(find "$staging" -type d -name files -path '*/DATA/*' -print -quit)
[[ -n "$dol" ]] || die "disc has no main.dol - not a Wii disc image?"
[[ -n "$rel" ]] || die "disc has no StaticR.rel - is this Mario Kart Wii?"
[[ -n "$data" ]] || die "disc has no DATA/files tree - not a Wii disc image?"
data=$(dirname "$data")

if (( have_data )); then
    echo "Reusing the existing Assets/DATA tree."
else
    # Stage the two files first: moving DATA would invalidate their paths.
    cp "$dol" "$staging/staged-main.dol"; cp "$rel" "$staging/staged-StaticR.rel"
    dol="$staging/staged-main.dol"; rel="$staging/staged-StaticR.rel"
    echo "Installing the disc filesystem into Assets/DATA ..."
    rm -rf "$assets/DATA"
    mv "$data" "$assets/DATA"
fi

install -m 644 "$dol" "$assets/main.dol"
install -m 644 "$rel" "$assets/StaticR.rel"

echo
sha256sum "$assets/main.dol" "$assets/StaticR.rel"
echo
dol_sha=$(sha256sum "$assets/main.dol" | cut -d' ' -f1)
if grep -rqs "$dol_sha" "$workspace/projects"; then
    echo "This DOL matches a pinned release manifest under projects/ - good to build."
else
    echo "warning: this DOL hash is not pinned by any projects/*/recomp.yml." >&2
    echo "         Only clean PAL (RMCP01), NTSC-U (RMCE01) and NTSC-J (RMCJ01) work." >&2
fi
